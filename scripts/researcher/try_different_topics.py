#!/usr/bin/env python3
"""
Guide 4 — Try Different Topics (async, concurrent).

Generates N fresh investment-research topics using OpenAI (gpt-5.4-mini)
and runs each concurrently through the alex-researcher App Runner
/research endpoint, building up the S3 Vectors knowledge base AND
stress-testing the service's horizontal scaling.

Default concurrency is 4 — a balance between:
  * exercising App Runner auto-scaling (forces a 2nd instance),
  * exercising Bedrock Nova Pro TPM headroom (each /research burns
    multi-turn tokens through LiteLLM, so 4 in flight ≈ 4× burst),
  * staying under typical per-account Bedrock throttles,
  * and not hammering OpenAI (topic generation is a single call anyway).

Tune with `--concurrency`. 5-6 is fine if you've raised Bedrock quotas;
drop to 2 if you start seeing ThrottlingException in App Runner logs.

Usage (from /scripts):
    uv sync
    uv run researcher/try_different_topics.py
    uv run researcher/try_different_topics.py --count 10 --concurrency 3
    uv run researcher/try_different_topics.py --model gpt-5.4-mini

Env (loaded from project root .env):
    OPENAI_API_KEY          required (topic generation)
    OPENAI_TOPIC_MODEL      optional override, default "gpt-5.4-mini"
"""

import argparse
import asyncio
import json
import os
import subprocess
import sys
import time
from datetime import date
from pathlib import Path

import httpx

try:
    from dotenv import load_dotenv

    env_path = Path(__file__).resolve().parent.parent.parent / ".env"
    load_dotenv(env_path, override=True)
except ImportError:
    pass

try:
    from openai import OpenAI
except ImportError:
    print("❌ openai package not installed. Run: uv add openai")
    sys.exit(1)


SERVICE_NAME = "alex-researcher"
AWS_PROFILE = "aiengineer"
DEFAULT_TOPIC_MODEL = os.getenv("OPENAI_TOPIC_MODEL", "gpt-5.4-mini")
# App Runner's routing layer caps requests around 120s. Each /research call
# takes 80-110s, so concurrency > 2 on a single instance queues requests past
# the 120s cap → 504s. 2 is a safer default until App Runner auto-scales up.
DEFAULT_CONCURRENCY = 2
# Retry on transient failures. App Runner emits:
#   429 — per-instance queue full while the autoscaler is booting new capacity
#         (takes 30-60s to spin a new instance, so backoff must be long)
#   500 — occasional MCP tool timeouts (browser_click, etc.) from Playwright
#   502/503/504 — routing/upstream flakes during cold starts or the 120s cap
#   408 — request timeout
# Connection errors (None status) are also retried.
DEFAULT_MAX_RETRIES = 3
# Per-status base backoff (seconds). Exponential: base * 2**attempt.
RETRY_BACKOFF_BY_STATUS = {
    429: 30.0,  # App Runner needs 30-60s to add instances → start high
    503: 15.0,
    502: 10.0,
    504: 10.0,
    500: 8.0,
    408: 5.0,
}
DEFAULT_RETRY_BACKOFF = 5.0  # connection errors / unknown
RETRYABLE_STATUS = {408, 429, 500, 502, 503, 504}

TOPIC_GEN_PROMPT = """\
You are a senior equity research analyst at a financial advisory firm.
Today's date is {today}. Generate {count} FRESH, DIVERSE, and SPECIFIC
investment research topics that reflect what is actually trending and
newsworthy RIGHT NOW (as of {today}) — tied to recent earnings, macro
releases, policy moves, sector rotations, or breaking corporate news.
These will be fed to an AI research agent that browses live web sources.

Requirements for each topic:
- Grounded in the current market environment as of {today} — reference
  recent quarters, upcoming catalysts, or timely themes, not evergreen generalities.
- Focus on publicly-traded US equities, sectors, macro themes, or asset classes
  relevant to portfolio management and retirement planning.
- Mix single-ticker deep dives (e.g. "NVIDIA AI chip market share"),
  sector/thematic angles (e.g. "GLP-1 drug impact on medical device makers"),
  and macro/cross-asset comparisons (e.g. "Gold vs Bitcoin as inflation hedge").
- Be concise — each topic should be 5-12 words, ready to paste as a search query.
- Avoid vague or evergreen prompts like "overview of the stock market".
- Do NOT repeat these seed examples verbatim:
    * NVIDIA AI chip market share
    * Apple services revenue growth
    * Gold vs Bitcoin as inflation hedge
    * Tesla competitive advantages
    * Microsoft cloud revenue growth

Return ONLY a JSON object of this exact shape, no prose:
{{"topics": ["topic 1", "topic 2", ...]}}
"""


def get_service_url() -> str:
    """Resolve the App Runner service URL via AWS CLI (aiengineer profile)."""
    try:
        result = subprocess.run(
            [
                "aws", "apprunner", "list-services",
                "--profile", AWS_PROFILE,
                "--query",
                f"ServiceSummaryList[?ServiceName=='{SERVICE_NAME}'].ServiceArn",
                "--output", "json",
            ],
            capture_output=True, text=True, check=True,
        )
        arns = json.loads(result.stdout)
        if not arns:
            print(f"❌ App Runner service '{SERVICE_NAME}' not found.")
            sys.exit(1)

        result = subprocess.run(
            [
                "aws", "apprunner", "describe-service",
                "--profile", AWS_PROFILE,
                "--service-arn", arns[0],
                "--query", "Service.ServiceUrl",
                "--output", "text",
            ],
            capture_output=True, text=True, check=True,
        )
        return result.stdout.strip()
    except subprocess.CalledProcessError as e:
        print(f"❌ AWS CLI error: {e.stderr or e}")
        sys.exit(1)


def generate_topics(count: int, model: str) -> list[str]:
    """Ask OpenAI for `count` fresh research topics."""
    api_key = os.getenv("OPENAI_API_KEY")
    if not api_key:
        print("❌ OPENAI_API_KEY not set in .env")
        sys.exit(1)

    client = OpenAI(api_key=api_key)
    today = date.today().isoformat()
    prompt = TOPIC_GEN_PROMPT.format(count=count, today=today)

    print(f"🧠 Generating {count} topics with model '{model}' (date context: {today})...")
    response = client.chat.completions.create(
        model=model,
        messages=[{"role": "user", "content": prompt}],
        response_format={"type": "json_object"},
    )
    content = response.choices[0].message.content or "{}"
    data = json.loads(content)
    topics = data.get("topics", [])
    if not topics:
        print(f"❌ Model returned no topics. Raw: {content}")
        sys.exit(1)
    return topics[:count]


async def _post_once(client: httpx.AsyncClient, url: str, topic: str) -> tuple[bool, str, int | None]:
    """One POST /research attempt. Returns (ok, preview_or_error, status_code)."""
    try:
        r = await client.post(url, json={"topic": topic})
        r.raise_for_status()
        body = (
            r.json()
            if r.headers.get("content-type", "").startswith("application/json")
            else r.text
        )
        text = body if isinstance(body, str) else json.dumps(body)
        preview = text[:180].replace("\n", " ") + ("..." if len(text) > 180 else "")
        return True, preview, r.status_code
    except httpx.HTTPStatusError as e:
        return False, f"HTTP {e.response.status_code}: {e.response.text[:180]}", e.response.status_code
    except httpx.RequestError as e:
        return False, f"Request error: {e}", None


async def run_research(
    client: httpx.AsyncClient,
    semaphore: asyncio.Semaphore,
    service_url: str,
    index: int,
    total: int,
    topic: str,
    max_retries: int,
) -> tuple[str, bool, float, str, int]:
    """POST /research with retries. Returns (topic, ok, elapsed, preview, attempts)."""
    url = f"https://{service_url}/research"
    async with semaphore:
        print(f"→ [{index}/{total}] START  {topic}")
        start = time.monotonic()
        attempts = 0
        last_msg = ""
        for attempt in range(max_retries + 1):
            attempts += 1
            ok, payload, status = await _post_once(client, url, topic)
            if ok:
                elapsed = time.monotonic() - start
                suffix = f" (attempt {attempts})" if attempts > 1 else ""
                print(f"✓ [{index}/{total}] DONE   {topic}  ({elapsed:.1f}s){suffix}")
                return topic, True, elapsed, payload, attempts
            last_msg = payload
            # Only retry on transient upstream issues
            retryable = status in RETRYABLE_STATUS or status is None
            if attempt < max_retries and retryable:
                base = RETRY_BACKOFF_BY_STATUS.get(status, DEFAULT_RETRY_BACKOFF)
                backoff = base * (2 ** attempt)
                print(
                    f"⟳ [{index}/{total}] RETRY  {topic}  attempt {attempts} failed "
                    f"(status={status} {last_msg[:70]}) — sleeping {backoff:.0f}s"
                )
                await asyncio.sleep(backoff)
                continue
            break
        elapsed = time.monotonic() - start
        print(f"✗ [{index}/{total}] FAIL   {topic}  ({elapsed:.1f}s, {attempts} attempts) — {last_msg}")
        return topic, False, elapsed, last_msg, attempts


async def warmup(client: httpx.AsyncClient, service_url: str) -> None:
    """Hit /health to wake the instance, then fire one small /research to
    install @playwright/mcp and load the Bedrock model before concurrent fan-out."""
    try:
        print("🔥 Warmup: GET /health ...")
        r = await client.get(f"https://{service_url}/health", timeout=30)
        r.raise_for_status()
        print("🔥 Warmup: POST /research (priming MCP + Bedrock — can take 60-120s)...")
        warm_topic = "S&P 500 sector performance overview"
        ok, msg, status = await _post_once(client, f"https://{service_url}/research", warm_topic)
        if ok:
            print("🔥 Warmup: ✓ instance primed\n")
        else:
            print(f"🔥 Warmup: ⚠️  first call failed ({msg[:100]}) — continuing anyway\n")
    except Exception as e:
        print(f"🔥 Warmup: ⚠️  {e} — continuing anyway\n")


async def run_all(
    service_url: str,
    topics: list[str],
    concurrency: int,
    timeout: int,
    max_retries: int,
    do_warmup: bool,
    stagger: float,
) -> list[tuple]:
    """Fan out research calls with bounded concurrency + retries + optional warmup."""
    semaphore = asyncio.Semaphore(concurrency)
    limits = httpx.Limits(max_connections=concurrency * 2, max_keepalive_connections=concurrency)
    async with httpx.AsyncClient(timeout=timeout, limits=limits) as client:
        if do_warmup:
            await warmup(client, service_url)

        async def _launch(i: int, topic: str):
            # Stagger starts so we don't hit App Runner with a thundering herd
            # before it decides to scale out a second instance.
            if stagger > 0:
                await asyncio.sleep(i * stagger)
            return await run_research(
                client, semaphore, service_url, i + 1, len(topics), topic, max_retries
            )

        tasks = [_launch(i, topic) for i, topic in enumerate(topics)]
        return await asyncio.gather(*tasks)


def main():
    parser = argparse.ArgumentParser(description="Run the researcher concurrently on N freshly-generated topics.")
    parser.add_argument("--count", type=int, default=20, help="Number of topics to generate (default: 20)")
    parser.add_argument(
        "--concurrency", type=int, default=DEFAULT_CONCURRENCY,
        help=f"Max in-flight /research calls (default: {DEFAULT_CONCURRENCY})",
    )
    parser.add_argument("--model", default=DEFAULT_TOPIC_MODEL, help=f"OpenAI model (default: {DEFAULT_TOPIC_MODEL})")
    parser.add_argument("--timeout", type=int, default=240, help="Per-request timeout seconds (default: 240)")
    parser.add_argument(
        "--max-retries", type=int, default=DEFAULT_MAX_RETRIES,
        help=f"Retries on 5xx/connection errors (default: {DEFAULT_MAX_RETRIES})",
    )
    parser.add_argument(
        "--stagger", type=float, default=15.0,
        help=(
            "Seconds to stagger each dispatch. App Runner takes 30-60s to spin a "
            "new instance when max_concurrency=1, so a generous stagger avoids a "
            "thundering-herd 429 wave before the autoscaler catches up (default: 15.0)"
        ),
    )
    parser.add_argument("--no-warmup", action="store_true", help="Skip the warmup call that primes the instance")
    args = parser.parse_args()

    print("=" * 64)
    print("Alex Researcher — Try Different Topics (async)")
    print("=" * 64)

    service_url = get_service_url()
    print(f"✅ Service:     https://{service_url}")
    print(f"⚙️  Concurrency: {args.concurrency}")
    print(f"⏱️  Timeout:     {args.timeout}s per request")
    print(f"🔁 Max retries: {args.max_retries} (per-status exponential backoff; 429 starts at 30s)")
    print(f"⏲️  Stagger:     {args.stagger}s between starts")
    print(f"🔥 Warmup:      {'disabled' if args.no_warmup else 'enabled'}\n")

    topics = generate_topics(args.count, args.model)
    print(f"\n📋 Generated {len(topics)} topics:")
    for i, t in enumerate(topics, 1):
        print(f"  {i:2d}. {t}")
    print()
    print("=" * 64)
    print(f"🚀 Dispatching {len(topics)} requests at concurrency={args.concurrency}")
    print("=" * 64)

    wall_start = time.monotonic()
    results = asyncio.run(
        run_all(
            service_url,
            topics,
            args.concurrency,
            args.timeout,
            args.max_retries,
            do_warmup=not args.no_warmup,
            stagger=args.stagger,
        )
    )
    wall_elapsed = time.monotonic() - wall_start

    ok = sum(1 for _, success, _, _, _ in results if success)
    fail = len(results) - ok
    total_cpu = sum(elapsed for _, _, elapsed, _, _ in results)
    total_attempts = sum(attempts for _, _, _, _, attempts in results)
    retried = sum(1 for _, _, _, _, attempts in results if attempts > 1)

    print()
    print("=" * 64)
    print("Summary")
    print("=" * 64)
    print(f"  Succeeded:    {ok}/{len(results)}")
    print(f"  Failed:       {fail}/{len(results)}")
    print(f"  Retried:      {retried} topic(s)  ({total_attempts} total attempts for {len(results)} topics)")
    print(f"  Wall time:    {wall_elapsed:.1f}s")
    print(f"  Sum of calls: {total_cpu:.1f}s  (speedup ≈ {total_cpu / wall_elapsed:.1f}×)")
    if fail:
        print("\n  Failures:")
        for topic, success, elapsed, msg, attempts in results:
            if not success:
                print(f"    ✗ {topic} ({attempts} attempts) — {msg}")
    print("\nNext: cd backend/ingest && uv run test_search_s3vectors.py \"<your query>\"")
    sys.exit(0 if fail == 0 else 1)


if __name__ == "__main__":
    main()

# Researcher Scripts

Helper scripts for **Guide 4: Researcher Agent** — health checks, bulk topic testing, and CloudWatch log tailing for the `alex-researcher` App Runner service.

## Prerequisites

- AWS CLI v2 with profile `aiengineer` configured
- App Runner service `alex-researcher` deployed (see Guide 4)
- For `try_different_topics.py`: `OPENAI_API_KEY` in project-root `.env`
- `jq` optional but recommended (pretty-prints JSON in health check)

## Scripts

| Script | Guide Section | Purpose |
|--------|---------------|---------|
| `health_check.sh` | Step 4 · Test Health Check | Resolves the App Runner service URL and calls `/health`. |
| `try_different_topics.py` | Step 5 · Try Different Topics | Generates N fresh trending topics via OpenAI and runs them concurrently through `/research` to stress-test auto-scaling. |
| `tail_logs.sh` | Troubleshooting | Tails CloudWatch logs for the App Runner service or scheduler Lambda, auto-resolving the random service-id hash. |

---

## `health_check.sh`

```bash
./scripts/researcher/health_check.sh
```

Resolves the `alex-researcher` App Runner URL via `aws --profile aiengineer`, calls `GET /health`, checks HTTP 200, and pretty-prints the JSON body with `jq` if available.

**Env overrides:**

| Variable | Default | Description |
|----------|---------|-------------|
| `AWS_PROFILE` | `aiengineer` | AWS profile |
| `AWS_REGION` | profile default | Region to look up the service in |
| `SERVICE_NAME` | `alex-researcher` | App Runner service name |

---

## `try_different_topics.py`

Stress-tests the researcher service with **N freshly-generated investment research topics** — uses OpenAI to produce trending topics (date-aware) and fans out concurrent `/research` calls with retries, warmup, and staggered dispatch.

**Setup (one-time):**
```bash
cd scripts
uv sync
```

**Run:**
```bash
uv run researcher/try_different_topics.py                              # 20 topics, concurrency 2
uv run researcher/try_different_topics.py --count 10 --concurrency 3
uv run researcher/try_different_topics.py --model gpt-5.4-mini
uv run researcher/try_different_topics.py --no-warmup --stagger 0       # fastest but more 504-prone
```

**Arguments:**

| Flag | Default | Description |
|------|---------|-------------|
| `--count` | `20` | Number of topics to generate and run |
| `--concurrency` | `2` | Max in-flight `/research` calls. Bump to 3-5 after `terraform apply` with `apprunner_max_concurrency=1`. |
| `--model` | `gpt-5.4-mini` | OpenAI model for topic generation |
| `--timeout` | `240` | Per-request client timeout (seconds) |
| `--max-retries` | `3` | Retries on 408/429/500/502/503/504/connection errors. Per-status backoff: 429=30s, 503=15s, 502/504=10s, 500=8s, 408=5s — all exponential. |
| `--stagger` | `15.0` | Seconds between dispatches. App Runner takes 30-60s to spin a new instance when `max_concurrency=1`, so a generous stagger avoids a thundering-herd 429 wave before the autoscaler catches up. |
| `--no-warmup` | off | Skip the warmup call that installs `@playwright/mcp` and loads Bedrock |

**What the script does, in order:**

1. Resolves the App Runner service URL via AWS CLI.
2. Calls OpenAI with a date-aware prompt asking for `count` fresh, 5-12-word investment research topics (earnings, macro, sector, cross-asset).
3. **Warmup**: serial `GET /health` + one throwaway `POST /research` to prime the instance (installs `@playwright/mcp`, loads Bedrock).
4. Fans out `count` concurrent requests under a `concurrency`-bounded semaphore, staggered by `--stagger` seconds.
5. Retries transient 5xx / connection errors with exponential backoff.
6. Prints a per-request progress line, then a summary with wall time, total CPU-time, speedup ratio, and failure details.

**Env (loaded from project root `.env`):**

| Variable | Required | Description |
|----------|----------|-------------|
| `OPENAI_API_KEY` | yes | For topic generation |
| `OPENAI_TOPIC_MODEL` | no | Override default model |

**Interpreting failures:**

- `HTTP 429: Max queue length has been reached` — App Runner's per-instance queue is full (with `max_concurrency=1` the queue is effectively 0) and the autoscaler hasn't booted a new instance yet. The script retries 429 with a 30s → 60s → 120s backoff, which usually rides through the scale-out. If you still see 429s after 3 retries, **increase `--stagger`** (e.g. `--stagger 30`) or bump `apprunner_max_size` in `terraform/4_researcher/variables.tf`.
- `HTTP 504: upstream request timeout` — App Runner's ~120s routing cap. Lower `--concurrency`, or `terraform apply` in `terraform/4_researcher` with `apprunner_max_concurrency=1` so each concurrent call gets its own instance.
- `HTTP 500: Error invoking MCP tool browser_click: Timed out` — Playwright MCP hung inside the agent turn. Transient; retried automatically. If persistent, increase the MCP timeout in `backend/researcher/server.py` or reduce `max_turns`.
- `Request error: ...` — network / client-side. Retried automatically.
- `Tool X not found in agent` — the model is hallucinating MCP tool names. Make sure `backend/researcher/server.py` uses Nova Pro (`bedrock/us.amazon.nova-pro-v1:0`), not gpt-oss.

**Tuning concurrency vs App Runner scaling:**

With `apprunner_max_concurrency=1`, each instance serves ONE request at a time and additional arrivals get HTTP 429 until a new instance boots (~30-60s). So the rhythm is:

| Client concurrency | What to expect |
|--------------------|----------------|
| 1 | Near-100% success, sequential, ~60-90s per call |
| 2-3 | Good success with default `--stagger 15` + retries |
| 4-5 | Requires `apprunner_max_size ≥ 5` AND `--stagger 20+`; expect some 429-then-retry noise |
| >5 | Bump `apprunner_max_size`; consider `apprunner_max_concurrency=2` (trades 504 risk for faster parallel throughput) |

---

## `tail_logs.sh`

Tails CloudWatch logs for the researcher stack. Auto-resolves the App Runner service-id hash, so you don't have to list log groups by hand.

```bash
./scripts/researcher/tail_logs.sh              # App Runner application logs (default)
./scripts/researcher/tail_logs.sh app          # same as default
./scripts/researcher/tail_logs.sh service      # App Runner build / service logs
./scripts/researcher/tail_logs.sh scheduler    # Scheduler Lambda logs
./scripts/researcher/tail_logs.sh list         # List all matching log groups
```

**Env overrides:**

| Variable | Default | Description |
|----------|---------|-------------|
| `AWS_PROFILE` | `aiengineer` | AWS profile |
| `AWS_REGION` | profile default | Region |
| `SINCE` | `5m` | How far back to start (`30m`, `1h`, `2d`, etc.) |

**Examples:**
```bash
# Watch app logs from the last hour, follow new events
SINCE=1h ./scripts/researcher/tail_logs.sh app

# Debug a failing deploy — show service/build logs
./scripts/researcher/tail_logs.sh service

# Check scheduler Lambda invocations (requires scheduler_enabled=true in terraform)
./scripts/researcher/tail_logs.sh scheduler
```

---

## Typical Workflow

```bash
# 1. Deploy the service
cd backend/researcher && uv run deploy.py

# 2. Verify it's healthy
./scripts/researcher/health_check.sh

# 3. (In one terminal) Follow application logs
./scripts/researcher/tail_logs.sh app

# 4. (In another terminal) Stress-test with 20 trending topics
cd scripts && uv run researcher/try_different_topics.py --count 20 --concurrency 3

# 5. Verify the knowledge base was populated
cd ../backend/ingest && uv run test_search_s3vectors.py "your query"
```

## Cost Notes

- App Runner bills provisioned memory on `apprunner_min_size` instances continuously + active CPU only during requests. With `min_size=1` at 2 GB it's ~$10/month idle.
- Each `/research` call triggers Bedrock Nova Pro (~$0.001-0.003 per call for a 15-turn run) plus SageMaker embedding invocations.
- For true zero cost when idle: `aws apprunner pause-service --service-arn ...` or `terraform destroy` in `terraform/4_researcher`.

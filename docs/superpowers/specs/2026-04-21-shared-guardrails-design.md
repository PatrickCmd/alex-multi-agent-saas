# Shared Guardrails Module for Alex Agents

**Date:** 2026-04-21
**Guide:** 8 (Enterprise), Section 4 (Guardrails)
**Scope:** Week 4

## Goal

Provide reusable guardrails — input sanitization, response-size truncation, chart-output validation, and retry-on-transient-failure — across all five Alex agents (Planner, Tagger, Reporter, Charter, Retirement) via a single shared Python package.

## Non-goals

- Audit logging / explainability rationales (Guide 8 Section 5)
- Per-agent copies of helper functions (rejected — drifts over time)
- WAF / VPC / GuardDuty infrastructure guardrails (Guide 8 Section 2)

## Current state

- **Charter** has an inline `validate_chart_data(chart_json)` in `backend/charter/lambda_handler.py` matching the guide.
- **All 5 agents** wrap their primary `async def run_*_agent` with a tenacity `@retry` for `litellm.exceptions.RateLimitError` only.
- **Planner** `invoke_lambda_agent()` at `backend/planner/agent.py:35-71` calls `lambda_client.invoke()` inside a bare try/except that swallows throttles and timeouts into `{"error": str(e)}` — no retry.
- **No agent** has input sanitization or response-size truncation.
- **User-provided text** reaching agent prompts: `account.name` (free text) and `account.account_purpose` (optional free text). Retirement-goals free text does not exist in the current schema; numeric preferences (`years_until_retirement`, `target_retirement_income`, `current_age`) do not need sanitization.

## Package layout

New package at `backend/guardrails/`. Uses a top-level `guardrails/` package directory (not `src/`) to avoid colliding with `alex-database`, which installs its modules under `src/` and owns the `from src import ...` namespace inside each Lambda.

```
backend/guardrails/
├── pyproject.toml         # name = "alex-guardrails"
├── guardrails/
│   ├── __init__.py        # public API re-exports
│   ├── sanitize.py
│   ├── truncate.py
│   ├── validators.py
│   └── retry.py
└── tests/
    ├── test_sanitize.py
    ├── test_truncate.py
    ├── test_validators.py
    └── test_retry.py
```

`pyproject.toml`:

```toml
[project]
name = "alex-guardrails"
version = "0.1.0"
description = "Shared guardrails for Alex agent Lambdas"
requires-python = ">=3.12"
dependencies = [
    "tenacity>=8.2.0",
]

[build-system]
requires = ["hatchling"]
build-backend = "hatchling.build"

[tool.hatch.build.targets.wheel]
packages = ["guardrails"]
```

## Public API

```python
# backend/guardrails/guardrails/__init__.py
from .sanitize import sanitize_user_input
from .truncate import truncate_response
from .validators import validate_chart_data
from .retry import AgentTemporaryError, retry_agent_invoke

__all__ = [
    "sanitize_user_input",
    "truncate_response",
    "validate_chart_data",
    "AgentTemporaryError",
    "retry_agent_invoke",
]
```

Inside agent code: `from guardrails import sanitize_user_input, truncate_response, validate_chart_data, AgentTemporaryError, retry_agent_invoke`.

### `sanitize_user_input(text: str) -> str`

Filters six prompt-injection patterns from Guide 8. Case-insensitive substring match. On hit, logs a warning and returns the literal string `"[INVALID INPUT DETECTED]"`. On `None` input, returns `""`.

Patterns:
1. `"ignore previous instructions"`
2. `"disregard all prior"`
3. `"forget everything"`
4. `"new instructions:"`
5. `"system:"`
6. `"assistant:"`

### `truncate_response(text: str, max_length: int = 50000) -> str`

Returns `text` if `len(text) <= max_length`, else `text[:max_length] + "\n\n[Response truncated due to length]"` and logs a warning with the original length. Default `50000` matches the guide.

### `validate_chart_data(chart_json: str) -> tuple[bool, str, dict]`

Lifted verbatim from `backend/charter/lambda_handler.py`. Returns `(is_valid, error_message, parsed_data)`. Validates JSON, `"charts"` key, array of charts, each chart's `"type"` and `"data"`, and per-type data-point shape for `"pie"` and `"bar"`.

### `AgentTemporaryError(Exception)`

Marker exception signaling a retryable failure during agent Lambda invocation.

### `retry_agent_invoke`

A tenacity decorator preset:

```python
retry_agent_invoke = retry(
    stop=stop_after_attempt(3),
    wait=wait_exponential(multiplier=1, min=2, max=10),
    retry=retry_if_exception_type((AgentTemporaryError, TimeoutError)),
    before_sleep=lambda rs: logger.info(
        f"Agent invoke: retrying in {rs.next_action.sleep}s (attempt {rs.attempt_number})"
    ),
)
```

Exported as a ready-to-use decorator so callers write `@retry_agent_invoke` with no arguments.

## Per-agent wiring

| Agent | Changes |
|---|---|
| **Planner** | Wrap `invoke_lambda_agent` (`backend/planner/agent.py`) with `@retry_agent_invoke`. Inside the except block, if error message contains `"throttl"`, `"timeout"`, or `"TooManyRequests"`, re-raise as `AgentTemporaryError`; otherwise return the existing `{"error": str(e)}` shape. |
| **Tagger** | Call `sanitize_user_input(name)` in `agent.py::classify_instrument` before formatting `CLASSIFICATION_PROMPT`. `truncate_response` is not applied — output is a structured Pydantic model, not free text. |
| **Reporter** | `sanitize_user_input` applied to `account["name"]` and `account["account_purpose"]` during portfolio-context building. `truncate_response(final_report)` before writing to DB. |
| **Charter** | `sanitize_user_input` on `account["name"]` during `analyze_portfolio`. Replace the local `validate_chart_data` with `from src.guardrails import validate_chart_data`. `truncate_response` is not applied — output is JSON validated separately. |
| **Retirement** | `truncate_response(final_output)` before writing to DB. No sanitization needed (numeric-only inputs). |

## Packaging changes

Each agent's `backend/<agent>/package_docker.py` currently mounts `/database` and runs:

```
pip install --target ./package --no-deps /database
```

Add, right after that line:

```
pip install --target ./package --no-deps /guardrails
```

And add the corresponding Docker `-v` mount:

```
"-v", f"{backend_dir}/guardrails:/guardrails",
```

Each agent's `backend/<agent>/pyproject.toml` adds the local editable dep alongside `alex-database`:

```toml
[tool.uv.sources]
alex-database = { path = "../database", editable = true }
alex-guardrails = { path = "../guardrails", editable = true }
```

And under `[project].dependencies`: `"alex-guardrails",`.

## Testing

### Unit tests (`backend/guardrails/tests/`)

- `test_sanitize.py`: each of six patterns blocked (case-insensitive), clean input passes through, `None` → `""`.
- `test_truncate.py`: short input unchanged; long input truncated with correct suffix; boundary at exactly `max_length`.
- `test_validators.py`: valid pie/bar charts pass; missing `charts` key fails; non-array `data` fails; invalid JSON fails gracefully.
- `test_retry.py`: `AgentTemporaryError` triggers three attempts then raises; `ValueError` (non-retryable) raises immediately.

Run with `uv run pytest` from `backend/guardrails/`.

### Integration

- Each agent's existing `test_simple.py` continues to pass — guardrails are additive and don't change happy-path behavior.
- `MOCK_LAMBDAS=true` in Planner exercises the retry decorator against the mock short-circuit without hitting AWS.

## Trade-offs

- **Pro:** Single source of truth; easy to extend (e.g., add more injection patterns); matches existing `database` shared-package pattern that students are already familiar with.
- **Con:** 6 files change per deployment (5 `package_docker.py` + 5 `pyproject.toml` + agent code + new package). Slightly larger Lambda zips (negligible — tenacity is already a transitive dep).
- **YAGNI:** No `AuditLogger`, no explainability rationales, no prompt-injection ML detection — Section 4 scope only.

## Rollout

1. Build the package + tests; run `uv run pytest`.
2. Wire up one agent (Charter — easiest, validator is already there and just moves). Run `test_simple.py` + deploy + `test_full.py`.
3. Repeat for Tagger, Reporter, Retirement, Planner in that order.
4. Final end-to-end test via `scripts/deploy.py` → trigger analysis from frontend → verify CloudWatch logs show guardrail activity.

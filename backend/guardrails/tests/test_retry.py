"""Tests for AgentTemporaryError and retry_agent_invoke."""

import pytest

from guardrails import AgentTemporaryError, retry_agent_invoke


def test_retries_three_times_on_temporary_error():
    call_count = {"n": 0}

    @retry_agent_invoke
    def always_fails():
        call_count["n"] += 1
        raise AgentTemporaryError("throttled")

    with pytest.raises(AgentTemporaryError):
        always_fails()

    assert call_count["n"] == 3


def test_succeeds_after_transient_failure():
    call_count = {"n": 0}

    @retry_agent_invoke
    def sometimes_fails():
        call_count["n"] += 1
        if call_count["n"] < 2:
            raise AgentTemporaryError("throttled")
        return "ok"

    assert sometimes_fails() == "ok"
    assert call_count["n"] == 2


def test_does_not_retry_on_value_error():
    call_count = {"n": 0}

    @retry_agent_invoke
    def raises_value_error():
        call_count["n"] += 1
        raise ValueError("permanent")

    with pytest.raises(ValueError):
        raises_value_error()

    assert call_count["n"] == 1


def test_retries_on_timeout_error():
    call_count = {"n": 0}

    @retry_agent_invoke
    def times_out():
        call_count["n"] += 1
        raise TimeoutError("slow")

    with pytest.raises(TimeoutError):
        times_out()

    assert call_count["n"] == 3


@pytest.mark.asyncio
async def test_retries_async_callable():
    call_count = {"n": 0}

    @retry_agent_invoke
    async def async_always_fails():
        call_count["n"] += 1
        raise AgentTemporaryError("throttled")

    with pytest.raises(AgentTemporaryError):
        await async_always_fails()

    assert call_count["n"] == 3

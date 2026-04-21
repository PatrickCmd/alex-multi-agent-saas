"""Tenacity-based retry for agent Lambda invocations."""

import logging

from tenacity import (
    retry,
    retry_if_exception_type,
    stop_after_attempt,
    wait_exponential,
)

logger = logging.getLogger(__name__)


class AgentTemporaryError(Exception):
    """Marker for retryable agent-invocation failures (throttles, timeouts)."""


retry_agent_invoke = retry(
    reraise=True,
    stop=stop_after_attempt(3),
    wait=wait_exponential(multiplier=1, min=2, max=10),
    retry=retry_if_exception_type((AgentTemporaryError, TimeoutError)),
    before_sleep=lambda rs: logger.info(
        "Agent invoke: retrying in %ss (attempt %s)",
        rs.next_action.sleep,
        rs.attempt_number,
    ),
)

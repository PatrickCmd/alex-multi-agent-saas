"""Input sanitization against prompt-injection patterns."""

import logging
from typing import Optional

logger = logging.getLogger(__name__)

_DANGEROUS_PATTERNS = (
    "ignore previous instructions",
    "disregard all prior",
    "forget everything",
    "new instructions:",
    "system:",
    "assistant:",
)

BLOCKED_MARKER = "[INVALID INPUT DETECTED]"


def sanitize_user_input(text: Optional[str]) -> str:
    """Return text unchanged, or a blocked marker if it contains an injection pattern.

    Matches are case-insensitive substring checks. `None` input yields an empty string.
    """
    if text is None:
        return ""

    lowered = text.lower()
    for pattern in _DANGEROUS_PATTERNS:
        if pattern in lowered:
            logger.warning("Potential prompt injection detected: %s", pattern)
            return BLOCKED_MARKER

    return text

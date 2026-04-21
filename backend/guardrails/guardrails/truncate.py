"""Response size cap to prevent runaway token usage."""

import logging

logger = logging.getLogger(__name__)

_SUFFIX = "\n\n[Response truncated due to length]"


def truncate_response(text: str, max_length: int = 50000) -> str:
    """Truncate `text` to `max_length` characters and append a marker if truncated."""
    if len(text) <= max_length:
        return text

    logger.warning("Response truncated from %d to %d characters", len(text), max_length)
    return text[:max_length] + _SUFFIX

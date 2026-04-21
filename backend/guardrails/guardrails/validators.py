"""Structured output validators for agent responses."""

import json
import logging
from typing import Any, Dict, Tuple

logger = logging.getLogger(__name__)


def validate_chart_data(chart_json: str) -> Tuple[bool, str, Dict[Any, Any]]:
    """Validate that charter-agent output is well-formed JSON with expected structure.

    Returns (is_valid, error_message, parsed_data).
    """
    try:
        data = json.loads(chart_json)

        required_keys = ["charts"]
        if not all(key in data for key in required_keys):
            return False, f"Missing required keys. Expected: {required_keys}", {}

        if not isinstance(data["charts"], list):
            return False, "Charts must be an array", {}

        for i, chart in enumerate(data["charts"]):
            if "type" not in chart:
                return False, f"Chart {i} missing 'type' field", {}
            if "data" not in chart:
                return False, f"Chart {i} missing 'data' field", {}
            if not isinstance(chart["data"], list):
                return False, f"Chart {i} data must be an array", {}

            if chart["type"] == "pie":
                for point in chart["data"]:
                    if "name" not in point or "value" not in point:
                        return False, "Pie chart data points must have 'name' and 'value'", {}
            elif chart["type"] == "bar":
                for point in chart["data"]:
                    if "category" not in point:
                        return False, "Bar chart data points must have 'category'", {}

        return True, "", data

    except json.JSONDecodeError as e:
        logger.error("Invalid JSON from charter agent: %s", e)
        return False, f"Invalid JSON: {e}", {}
    except Exception as e:
        logger.error("Unexpected error validating chart data: %s", e)
        return False, f"Validation error: {e}", {}

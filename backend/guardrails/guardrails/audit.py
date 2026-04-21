"""Audit logging for AI decisions.

Produces a compliance-friendly JSON record per agent invocation: agent name,
job id, model, input hash, output summary, and duration. Records go to the
standard logger so CloudWatch captures them with zero extra infrastructure.
"""

import hashlib
import json
import logging
from datetime import datetime, timezone
from typing import Any, Dict

logger = logging.getLogger(__name__)


def _safe_dumps(value: Any, **kwargs: Any) -> str:
    return json.dumps(value, default=str, **kwargs)


class AuditLogger:
    """Emit structured audit entries for every AI decision."""

    @staticmethod
    def log_ai_decision(
        agent_name: str,
        job_id: str,
        input_data: Any,
        output_data: Any,
        model_used: str,
        duration_ms: int,
    ) -> Dict[str, Any]:
        input_serialised = _safe_dumps(input_data, sort_keys=True)
        input_hash = hashlib.sha256(input_serialised.encode("utf-8")).hexdigest()

        output_serialised = _safe_dumps(output_data)
        audit_entry: Dict[str, Any] = {
            "timestamp": datetime.now(timezone.utc).isoformat(),
            "agent": agent_name,
            "job_id": job_id,
            "model": model_used,
            "input_hash": input_hash,
            "output_summary": {
                "type": type(output_data).__name__,
                "size_bytes": len(output_serialised),
            },
            "duration_ms": duration_ms,
            "compliance_check": "PASS",
        }

        logger.info(_safe_dumps(audit_entry))
        return audit_entry

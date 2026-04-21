"""Tests for the AuditLogger compliance trail."""

import json
import logging

import pytest

from guardrails import AuditLogger


class TestAuditLogger:
    def test_returns_audit_entry_with_required_fields(self):
        entry = AuditLogger.log_ai_decision(
            agent_name="TestAgent",
            job_id="job-123",
            input_data={"symbol": "SPY"},
            output_data={"result": "ok"},
            model_used="us.amazon.nova-pro-v1:0",
            duration_ms=1500,
        )
        assert entry["agent"] == "TestAgent"
        assert entry["job_id"] == "job-123"
        assert entry["model"] == "us.amazon.nova-pro-v1:0"
        assert entry["duration_ms"] == 1500
        assert "timestamp" in entry
        assert "input_hash" in entry
        assert "output_summary" in entry
        assert entry["compliance_check"] == "PASS"

    def test_input_hash_is_deterministic_regardless_of_key_order(self):
        entry_a = AuditLogger.log_ai_decision(
            agent_name="A", job_id="j",
            input_data={"a": 1, "b": 2},
            output_data={}, model_used="m", duration_ms=0,
        )
        entry_b = AuditLogger.log_ai_decision(
            agent_name="A", job_id="j",
            input_data={"b": 2, "a": 1},
            output_data={}, model_used="m", duration_ms=0,
        )
        assert entry_a["input_hash"] == entry_b["input_hash"]

    def test_input_hash_differs_for_different_input(self):
        entry_a = AuditLogger.log_ai_decision(
            agent_name="A", job_id="j", input_data={"a": 1},
            output_data={}, model_used="m", duration_ms=0,
        )
        entry_b = AuditLogger.log_ai_decision(
            agent_name="A", job_id="j", input_data={"a": 2},
            output_data={}, model_used="m", duration_ms=0,
        )
        assert entry_a["input_hash"] != entry_b["input_hash"]

    def test_output_summary_captures_type_and_size(self):
        output = {"key": "value"}
        entry = AuditLogger.log_ai_decision(
            agent_name="A", job_id="j", input_data={},
            output_data=output, model_used="m", duration_ms=0,
        )
        assert entry["output_summary"]["type"] == "dict"
        assert entry["output_summary"]["size_bytes"] == len(json.dumps(output))

    def test_logs_audit_entry_as_parseable_json(self, caplog):
        with caplog.at_level(logging.INFO, logger="guardrails.audit"):
            AuditLogger.log_ai_decision(
                agent_name="Planner", job_id="job-xyz",
                input_data={"x": 1}, output_data={"y": 2},
                model_used="nova", duration_ms=42,
            )
        json_message = next(
            (r.message for r in caplog.records if r.name == "guardrails.audit"),
            None,
        )
        assert json_message is not None, "AuditLogger did not emit a log record"
        parsed = json.loads(json_message)
        assert parsed["agent"] == "Planner"
        assert parsed["job_id"] == "job-xyz"

    def test_handles_string_output(self):
        entry = AuditLogger.log_ai_decision(
            agent_name="Reporter", job_id="j",
            input_data={}, output_data="## Report\nContent",
            model_used="m", duration_ms=100,
        )
        assert entry["output_summary"]["type"] == "str"
        assert entry["output_summary"]["size_bytes"] > 0

    def test_handles_none_output(self):
        entry = AuditLogger.log_ai_decision(
            agent_name="A", job_id="j", input_data={},
            output_data=None, model_used="m", duration_ms=0,
        )
        assert entry["output_summary"]["type"] == "NoneType"

    def test_handles_non_json_serializable_input(self):
        """Non-serializable values (like Decimals) should not raise."""
        from decimal import Decimal
        entry = AuditLogger.log_ai_decision(
            agent_name="A", job_id="j",
            input_data={"price": Decimal("123.45")},
            output_data={}, model_used="m", duration_ms=0,
        )
        assert "input_hash" in entry
        assert len(entry["input_hash"]) == 64  # SHA256 hex length

"""Tests for validate_chart_data."""

import json

from guardrails import validate_chart_data


def test_valid_pie_chart():
    payload = json.dumps({
        "charts": [
            {
                "type": "pie",
                "data": [
                    {"name": "Equity", "value": 70},
                    {"name": "Bonds", "value": 30},
                ],
            }
        ]
    })
    is_valid, err, data = validate_chart_data(payload)
    assert is_valid is True
    assert err == ""
    assert data["charts"][0]["type"] == "pie"


def test_valid_bar_chart():
    payload = json.dumps({
        "charts": [{"type": "bar", "data": [{"category": "Tech", "value": 10}]}]
    })
    is_valid, err, _ = validate_chart_data(payload)
    assert is_valid is True
    assert err == ""


def test_invalid_json():
    is_valid, err, data = validate_chart_data("{not json")
    assert is_valid is False
    assert "Invalid JSON" in err
    assert data == {}


def test_missing_charts_key():
    is_valid, err, _ = validate_chart_data(json.dumps({"foo": []}))
    assert is_valid is False
    assert "Missing required keys" in err


def test_charts_not_array():
    is_valid, err, _ = validate_chart_data(json.dumps({"charts": "not an array"}))
    assert is_valid is False
    assert "must be an array" in err


def test_chart_missing_type():
    is_valid, err, _ = validate_chart_data(json.dumps({"charts": [{"data": []}]}))
    assert is_valid is False
    assert "missing 'type'" in err


def test_chart_missing_data():
    is_valid, err, _ = validate_chart_data(json.dumps({"charts": [{"type": "pie"}]}))
    assert is_valid is False
    assert "missing 'data'" in err


def test_pie_data_missing_value():
    payload = json.dumps({"charts": [{"type": "pie", "data": [{"name": "Equity"}]}]})
    is_valid, err, _ = validate_chart_data(payload)
    assert is_valid is False
    assert "'name' and 'value'" in err


def test_bar_data_missing_category():
    payload = json.dumps({"charts": [{"type": "bar", "data": [{"value": 10}]}]})
    is_valid, err, _ = validate_chart_data(payload)
    assert is_valid is False
    assert "'category'" in err

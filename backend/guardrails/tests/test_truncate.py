"""Tests for truncate_response."""

from guardrails import truncate_response

SUFFIX = "\n\n[Response truncated due to length]"


def test_short_text_unchanged():
    text = "a" * 100
    assert truncate_response(text, max_length=1000) == text


def test_exactly_max_length_unchanged():
    text = "a" * 50
    assert truncate_response(text, max_length=50) == text


def test_longer_than_max_truncated_with_suffix():
    text = "a" * 100
    result = truncate_response(text, max_length=50)
    assert result == ("a" * 50) + SUFFIX


def test_default_max_length_50000():
    text = "x" * 60000
    result = truncate_response(text)
    assert result == ("x" * 50000) + SUFFIX


def test_empty_string_unchanged():
    assert truncate_response("") == ""

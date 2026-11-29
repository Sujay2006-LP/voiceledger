"""
tests/test_wake.py — Pytest suite for "Hey Dora" wake-word parsing
===================================================================
"""

import os
import sys

sys.path.insert(0, os.path.join(os.path.dirname(__file__), "..", "api"))

from nlu import strip_wake


class TestStripWakeDora:
    def test_hey_dora_with_command(self):
        assert strip_wake("Hey Dora, Ramesh ka kitna baaki hai") == "ramesh ka kitna baaki hai"

    def test_hii_doora_alias(self):
        assert strip_wake("hii doora") == ""

    def test_arre_dhora_with_command(self):
        assert strip_wake("Arre dhora rice 2 kg diya") == "rice 2 kg diya"

    def test_ok_dorra_only(self):
        assert strip_wake("okay dorra") == ""

    def test_strict_rejects_dora_alone(self):
        assert strip_wake("Dora Ramesh ko rice diya", strict=True) is None

    def test_non_strict_accepts_dora_alone(self):
        assert strip_wake("Dora Ramesh ko rice diya", strict=False) == "ramesh ko rice diya"

    def test_no_wake_word_returns_none(self):
        assert strip_wake("Ramesh ko 2 kg rice diya") is None

    def test_empty_returns_none(self):
        assert strip_wake("   ") is None

    def test_extra_alias_supported(self):
        assert strip_wake("hey doraa check stock", extra_aliases=["doraa"]) == "check stock"

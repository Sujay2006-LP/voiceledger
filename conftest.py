# conftest.py — shared pytest configuration for VoiceLedger
# ==========================================================
# This file is automatically loaded by pytest.
# It sits at the project root so pytest can discover tests/ and api/ from here.

# No fixtures here — all fixtures live in tests/test_rules.py.
# This file simply ensures the project root is on sys.path, which lets
# tests do `import db`, `import rules`, etc. via the sys.path.insert in
# test_rules.py itself.

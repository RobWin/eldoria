"""Run the animation tool tests headless: py -I tools/anim/tests/run.py

Cache-free tests run everywhere. Tests that need the git-ignored .cache/anim skip with a visible notice. The run FAILS
when fewer than EXPECTED_CACHE_FREE tests ran without being skipped, so a missing cache or a deleted test class cannot
turn CI green silently. Raise the number when you add cache-free tests."""
import os
import sys
import unittest

EXPECTED_CACHE_FREE = 49

here = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, here)
suite = unittest.defaultTestLoader.discover(here, pattern="test_*.py")
result = unittest.TextTestRunner(verbosity=1).run(suite)
ran = result.testsRun - len(result.skipped)
print("cache-free tests that ran: %d (expected at least %d); skipped without cache: %d" % (ran, EXPECTED_CACHE_FREE, len(result.skipped)))
if result.skipped:
    print("NOTICE: %d real-source test(s) skipped - run py -I tools/anim/fetch.py kaykit / quaternius-ual1 / quaternius-ual2 to enable them" % len(result.skipped))
if ran < EXPECTED_CACHE_FREE:
    print("FAIL: fewer cache-free tests ran than expected", file=sys.stderr)
    sys.exit(1)
sys.exit(0 if result.wasSuccessful() else 1)

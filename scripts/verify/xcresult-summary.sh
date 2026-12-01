#!/usr/bin/env bash
set -uo pipefail
python3 -c '
import json
import sys

try:
    summary = json.load(sys.stdin)
    result = summary["result"]
    fields = ("totalTestCount", "passedTests", "failedTests", "skippedTests", "expectedFailures")
    counts = [summary[field] for field in fields]
    if not isinstance(result, str) or any(type(count) is not int or count < 0 for count in counts):
        raise ValueError("invalid result or test counts")
    failures = summary["testFailures"]
    if not isinstance(failures, list):
        raise ValueError("invalid testFailures")
    print("tests: result={} total={} passed={} failed={} skipped={} expected_failures={}".format(result, *counts))
    if result != "Passed" or counts[0] == 0 or counts[1] == 0:
        for failure in failures:
            print("{}: {}".format(failure["testName"], failure["failureText"]))
        sys.exit(1)
except (ValueError, KeyError, TypeError) as error:
    print("xcresult-summary: invalid JSON summary: {}".format(error), file=sys.stderr)
    sys.exit(1)
'

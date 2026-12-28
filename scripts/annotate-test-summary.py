#!/usr/bin/env python3
"""Turn an xcresult test summary into GitHub annotations.

A job's annotations stay readable after its logs and artifacts expire or can't be fetched, so a run that
xcodebuild ended with an error, but where every reported case passed, still says why.
"""
import argparse
import json
from pathlib import Path

MAX_FAILURES = 10
MAX_TEXT = 400


def escape(text):
    """Escape a value for a workflow command, as GitHub's toolkit does."""
    return str(text).replace('%', '%25').replace('\r', '%0D').replace('\n', '%0A')


def escape_property(text):
    """Escape a workflow command property, such as its title."""
    return escape(text).replace(':', '%3A').replace(',', '%2C')


def annotations(summary, label):
    result = summary.get('result', 'missing')
    if result == 'Passed':
        return []
    counts = ', '.join(f'{field} {summary.get(field, "?")}' for field in
        ('totalTestCount', 'passedTests', 'failedTests', 'skippedTests', 'expectedFailures'))
    lines = [f'::error title={escape_property(label)} result {escape(result)}::{escape(counts)}']
    for insight in summary.get('topInsights') or []:
        text = insight.get('text') if isinstance(insight, dict) else insight
        if text:
            lines.append(f'::warning title={escape_property(label)} insight::{escape(str(text)[:MAX_TEXT])}')
    failures = summary.get('testFailures') or []
    for failure in failures[:MAX_FAILURES]:
        name = failure.get('testIdentifierString') or failure.get('testName') or 'unknown test'
        text = (failure.get('failureText') or '').strip()[:MAX_TEXT]
        lines.append(f'::error title={escape_property(label)} failure::{escape(name)}: {escape(text)}')
    if len(failures) > MAX_FAILURES:
        lines.append(f'::error title={escape_property(label)} failure::{len(failures) - MAX_FAILURES} more failures')
    return lines


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('summary', type=Path)
    parser.add_argument('--label', required=True)
    args = parser.parse_args()
    if not args.summary.is_file() or args.summary.stat().st_size == 0:
        print(f'::warning title={escape_property(args.label)}::No test summary was written')
    else:
        try:
            summary = json.loads(args.summary.read_text())
        except json.JSONDecodeError as error:
            print(f'::warning title={escape_property(args.label)}::Test summary is not JSON: {escape(error)}')
        else:
            for line in annotations(summary, args.label):
                print(line)

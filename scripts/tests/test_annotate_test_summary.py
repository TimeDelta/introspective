import importlib.util
from pathlib import Path
import unittest

spec = importlib.util.spec_from_file_location('annotate', Path(__file__).resolve().parents[1] / 'annotate-test-summary.py')
annotate = importlib.util.module_from_spec(spec)
spec.loader.exec_module(annotate)


class TestSummaryAnnotations(unittest.TestCase):
    def test_passed_run_adds_nothing(self):
        self.assertEqual(annotate.annotations({'result': 'Passed'}, 'UI preflight'), [])

    def test_failed_run_with_no_failed_case_still_reports_its_result_and_counts(self):
        lines = annotate.annotations({'result': 'Failed', 'totalTestCount': 6, 'passedTests': 6, 'failedTests': 0,
            'skippedTests': 0, 'expectedFailures': 0}, 'UI preflight')
        self.assertEqual(lines, ['::error title=UI preflight result Failed::totalTestCount 6, passedTests 6, '
            'failedTests 0, skippedTests 0, expectedFailures 0'])

    def test_insights_and_failures_are_listed_and_escaped(self):
        lines = annotate.annotations({'result': 'Failed', 'topInsights': [{'text': 'Runner crashed\nonce'}],
            'testFailures': [{'testIdentifierString': 'A/b()', 'failureText': '50% done'}]}, 'UI 1/3')
        self.assertIn('::warning title=UI 1/3 insight::Runner crashed%0Aonce', lines)
        self.assertIn('::error title=UI 1/3 failure::A/b(): 50%25 done', lines)

    def test_failures_past_the_limit_are_counted(self):
        failures = [{'testName': f't{index}', 'failureText': 'x'} for index in range(12)]
        lines = annotate.annotations({'result': 'Failed', 'testFailures': failures}, 'UI')
        self.assertEqual(sum('failure::t' in line for line in lines), annotate.MAX_FAILURES)
        self.assertEqual(lines[-1], '::error title=UI failure::2 more failures')


if __name__ == '__main__':
    unittest.main()

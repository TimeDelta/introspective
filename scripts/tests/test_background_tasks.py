from pathlib import Path
import plistlib
import re
import unittest


ROOT = Path(__file__).resolve().parents[2]


class BackgroundTaskIdentifiers(unittest.TestCase):
    """iOS refuses to schedule a background task whose identifier Info.plist doesn't list."""

    def test_every_registered_task_identifier_is_permitted_and_background_fetch_is_on(self):
        source = (ROOT / 'Introspective' / 'AppDelegate.swift').read_text(encoding='utf-8')
        identifiers = set(re.findall(r'static let taskIdentifier = "([^"]+)"', source))
        self.assertEqual(identifiers, {'com.bnova.Introspective.reminder-refresh'})
        with open(ROOT / 'Introspective' / 'Info.plist', 'rb') as plist_file:
            info = plistlib.load(plist_file)
        self.assertTrue(identifiers <= set(info.get('BGTaskSchedulerPermittedIdentifiers', [])))
        self.assertIn('fetch', info.get('UIBackgroundModes', []))


if __name__ == '__main__':
    unittest.main()

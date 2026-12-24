#!/usr/bin/env python3
"""Prove the UI runner never selects implicit or physical targets."""
import importlib.util
import os
import unittest
from pathlib import Path
from tempfile import TemporaryDirectory
from unittest.mock import patch

spec = importlib.util.spec_from_file_location('android_ui_runner', Path(__file__).with_name('run-android-ui-tests.py'))
runner = importlib.util.module_from_spec(spec)
spec.loader.exec_module(runner)

class AndroidUITargetTests(unittest.TestCase):
    def test_rejects_physical_missing_and_multiple_targets(self):
        for serial in ['', 'physical-phone', 'emulator-5554,physical-phone', 'emulator-5554 emulator-5556']:
            with self.assertRaises(ValueError):
                runner.command(serial, ['com.example.Test#case'])

    def test_pins_the_task_serial_and_requires_cases(self):
        command = runner.command('emulator-5554', ['com.example.Test#case'])
        self.assertEqual(command[0:2], ['./gradlew', 'connectedDebugAndroidTest'])
        self.assertNotIn('--serial', command)
        with self.assertRaises(ValueError):
            runner.command('emulator-5554', [])
        with self.assertRaises(ValueError):
            runner.command('emulator-5554', ['--all-devices'])

    def test_topic_private_acceptance_requires_explicit_opt_in(self):
        argument = '-Pandroid.testInstrumentationRunnerArguments.had72Topics=1'
        selector = ['com.example.Test#case']
        self.assertNotIn(argument, runner.command('emulator-5554', selector))
        self.assertIn(argument, runner.command('emulator-5554', selector, had72_topics=True))

    def test_requires_emulator_property_before_gradle(self):
        with patch('sys.argv', ['runner', '--serial', 'emulator-5554', '--class', 'com.example.Test']), patch.object(runner.subprocess, 'check_output', side_effect=['device\n', '0\n']), patch.object(runner.subprocess, 'call') as gradle:
            with self.assertRaises(SystemExit):
                runner.main()
            gradle.assert_not_called()

    def test_overrides_ambient_serial_and_uses_explicit_adb(self):
        with patch('sys.argv', ['runner', '--serial', 'emulator-5554', '--class', 'com.example.Test']), patch.dict(runner.os.environ, {'ANDROID_SERIAL':'unrelated-phone'}), patch.object(runner.subprocess, 'check_output', side_effect=['device\n','1\n']) as adb, patch.object(runner.subprocess, 'call', return_value=0) as gradle:
            self.assertEqual(runner.main(),0)
            self.assertTrue(all(call.args[0][1:3] == ['-s','emulator-5554'] for call in adb.call_args_list))
            self.assertEqual(gradle.call_args.kwargs['env']['ANDROID_SERIAL'],'emulator-5554')
            self.assertNotIn('--serial',gradle.call_args.args[0])

class AndroidUIResultTests(unittest.TestCase):
    def run_selector(self, fresh=None, stale=None, selector='com.example.Test#case', gradle_exit=0, update=None):
        with TemporaryDirectory() as tmp:
            root = Path(tmp)
            report = root / 'android/app/build/outputs/androidTest-results/connected/debug/TEST-device.xml'
            report.parent.mkdir(parents=True)
            if stale is not None:
                report.write_text(stale)

            def gradle(*args, **kwargs):
                if update is not None:
                    update(report)
                if fresh is not None:
                    report.write_text(fresh)
                return gradle_exit

            selectors = (selector,) if isinstance(selector, str) else selector
            args = [arg for value in selectors for arg in ('--class', value)]
            with (
                patch('sys.argv', ['runner', '--serial', 'emulator-5554', *args]),
                patch.object(runner, 'ROOT', root),
                patch.object(runner.subprocess, 'check_output', side_effect=['device\n', '1\n']),
                patch.object(runner.subprocess, 'call', side_effect=gradle),
            ):
                return runner.main()

    def test_explicit_method_requires_a_fresh_matching_pass(self):
        passed = ('<testsuites tests="1"><testsuite tests="1">'
                  '<testcase classname="com.example.Test" name="case"/>'
                  '</testsuite></testsuites>')
        self.assertEqual(self.run_selector(fresh=passed), 0)
        for name, xml in {
            'absent': None,
            'zero tests': '<testsuite tests="0"/>',
            'other method': passed.replace('name="case"', 'name="other"'),
            'skipped': passed.replace('/>', '><skipped/></testcase>'),
            'failed': passed.replace('/>', '><failure/></testcase>'),
            'error': passed.replace('/>', '><error/></testcase>'),
            'duplicate': passed.replace('</testsuite>', '<testcase classname="com.example.Test" name="case"/></testsuite>'),
            'malformed report': '<testsuite',
        }.items():
            with self.subTest(name=name):
                self.assertNotEqual(self.run_selector(fresh=xml), 0)
        self.assertNotEqual(self.run_selector(stale=passed), 0)
        previous = passed.replace('<testsuites ', '<testsuites timestamp="2026-10-26T22:00:00" ')
        current = passed.replace('<testsuites ', '<testsuites timestamp="2026-10-26T23:00:00" ')
        self.assertEqual(self.run_selector(stale=previous, fresh=current), 0)
        self.assertEqual(self.run_selector(stale=previous, fresh=previous), 1)

    def test_prior_xml_is_not_a_new_pass_after_metadata_change_or_copy(self):
        passed = '<testsuite tests="1"><testcase classname="com.example.Test" name="case"/></testsuite>'
        for action, update in {
            'mode': lambda path: path.chmod(0o600),
            'timestamp': lambda path: os.utime(path, (1, 1)),
            'copy': lambda path: path.with_name('TEST-replay.xml').write_bytes(path.read_bytes()),
        }.items():
            with self.subTest(action=action):
                self.assertEqual(self.run_selector(stale=passed, update=update), 1)

    def test_mixed_selection_requires_every_explicit_case(self):
        xml = ('<testsuites tests="2"><testsuite tests="2">'
               '<testcase classname="com.example.Test" name="first"/>'
               '<testcase classname="com.example.Test" name="second"/>'
               '</testsuite></testsuites>')
        selector = 'com.example.Test#first', 'com.example.Test#second', 'com.example.Other'
        self.assertEqual(self.run_selector(fresh=xml, selector=selector), 0)
        self.assertNotEqual(self.run_selector(fresh=xml.replace('name="second"', 'name="third"'), selector=selector), 0)

    def test_class_scope_retains_optional_skips(self):
        skipped = '<testsuite tests="1"><testcase classname="com.example.Test" name="case"><skipped/></testcase></testsuite>'
        self.assertEqual(self.run_selector(fresh=skipped, selector='com.example.Test'), 0)

    def test_preserves_gradle_failure(self):
        self.assertEqual(self.run_selector(gradle_exit=42), 42)


if __name__ == '__main__':
    unittest.main()

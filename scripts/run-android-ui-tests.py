#!/usr/bin/env python3
"""Run selected instrumentation cases on one verified emulator."""
import argparse
import hashlib
import os
import re
import subprocess
import sys
from pathlib import Path
from xml.etree import ElementTree

ROOT = Path(__file__).resolve().parents[1]


def command(serial, classes, had72_topics=False):
    if not re.fullmatch(r'emulator-[0-9]+', serial):
        raise ValueError('UI verification requires one emulator serial; physical and multiple targets are rejected')
    if not classes or any(not re.fullmatch(r'[A-Za-z0-9_.$]+(?:#[A-Za-z0-9_]+)?', name) for name in classes):
        raise ValueError('Select at least one package.Class or package.Class#method')
    gradle = ['./gradlew', 'connectedDebugAndroidTest',
              '-Pandroid.testInstrumentationRunnerArguments.class=' + ','.join(classes)]
    if had72_topics:
        gradle.append('-Pandroid.testInstrumentationRunnerArguments.had72Topics=1')
    return gradle


def reports(directory):
    for path in directory.glob('TEST-*.xml'):
        if path.is_file() and not path.is_symlink():
            yield path.read_bytes()


def require_passes(directory, before, methods):
    passed, invalid = set(), set()
    for content in reports(directory):
        if hashlib.sha256(content).digest() in before:
            continue
        report = ElementTree.fromstring(content)
        if int(report.get('tests', '0')) <= 0:
            continue
        for case in report.iter('testcase'):
            method = f"{case.get('classname')}#{case.get('name')}"
            if method not in methods:
                continue
            if method in passed or any(node.tag in {'skipped', 'failure', 'error'} for node in case):
                invalid.add(method)
            else:
                passed.add(method)
    unverified = methods - (passed - invalid)
    if unverified:
        raise ValueError('Expected one fresh passing result for: ' + ', '.join(sorted(unverified)))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--serial', required=True)
    parser.add_argument('--class', dest='classes', action='append', required=True)
    parser.add_argument('--had72-topics', action='store_true')
    args = parser.parse_args()
    try:
        gradle = command(args.serial, args.classes, args.had72_topics)
        sdk = Path(os.environ.get('ANDROID_HOME', Path.home() / 'Library/Android/sdk'))
        adb = str(sdk / 'platform-tools/adb')
        def read(*parts):
            return subprocess.check_output([adb, '-s', args.serial, *parts], text=True, timeout=15).strip()
        if read('get-state') != 'device' or read('shell', 'getprop', 'ro.kernel.qemu') != '1':
            raise ValueError('The selected target is not a running emulator')
    except (ValueError, OSError, subprocess.SubprocessError) as error:
        parser.exit(2, str(error) + '\n')
    environment = dict(os.environ, ANDROID_SERIAL=args.serial)
    android = ROOT / 'android'
    results = android / 'app/build/outputs/androidTest-results/connected/debug'
    methods = {selector for selector in args.classes if '#' in selector}
    try:
        before = {hashlib.sha256(content).digest() for content in reports(results)} if methods else set()
        print(f'Running {len(args.classes)} selected UI case/class entries on {args.serial}', flush=True)
        status = subprocess.call(gradle, cwd=android, env=environment)
        if status == 0 and methods:
            require_passes(results, before, methods)
        return status
    except (ElementTree.ParseError, OSError, ValueError) as error:
        print(f'Android UI verification failed: {error}', file=sys.stderr)
        return 1


if __name__ == '__main__':
    raise SystemExit(main())

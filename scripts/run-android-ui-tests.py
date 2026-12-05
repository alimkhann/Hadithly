#!/usr/bin/env python3
"""Run selected instrumentation cases on one verified emulator."""
import argparse
import os
import re
import subprocess
import sys
from pathlib import Path
from xml.etree import ElementTree

ROOT = Path(__file__).resolve().parents[1]


def command(serial, classes):
    if not re.fullmatch(r'emulator-[0-9]+', serial):
        raise ValueError('UI verification requires one emulator serial; physical and multiple targets are rejected')
    if not classes or any(not re.fullmatch(r'[A-Za-z0-9_.$]+(?:#[A-Za-z0-9_]+)?', name) for name in classes):
        raise ValueError('Select at least one package.Class or package.Class#method')
    return ['./gradlew', 'connectedDebugAndroidTest',
            '-Pandroid.testInstrumentationRunnerArguments.class=' + ','.join(classes)]


def report_versions(directory):
    versions = {}
    for path in directory.glob('TEST-*.xml'):
        if path.is_file() and not path.is_symlink():
            st = path.stat()
            versions[path] = (st.st_ino, st.st_size, st.st_mtime_ns, st.st_ctime_ns)
    return versions


def require_passes(directory, before, methods):
    passed, invalid = set(), set()
    for path, version in report_versions(directory).items():
        if before.get(path) == version:
            continue
        report = ElementTree.parse(path).getroot()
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
    args = parser.parse_args()
    try:
        gradle = command(args.serial, args.classes)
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
        before = report_versions(results) if methods else {}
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

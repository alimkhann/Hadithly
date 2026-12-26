# /// script
# requires-python = ">=3.12"
# dependencies = ["actionlint-py==1.7.12.25", "ruff==0.14.14", "shellcheck-py==0.11.0.1"]
# ///
from __future__ import annotations

import argparse
import base64
import hashlib
import json
import os
import re
import shlex
import subprocess
import sys
import tempfile
import urllib.request
import xml.etree.ElementTree as ET
from collections import defaultdict
from dataclasses import dataclass
from pathlib import Path
from typing import Iterable

ROOT = Path(__file__).resolve().parents[1]
XCODE_BUILD = "27B52"
STYLE_ADOPTION = "1b5923d6ecd2f7380ce5b5d2c04708aa5a822370"
KTLINT_VERSION = "1.7.1"
KTLINT_SHA256 = "5f3de4ee4014137b05c72ed68eb46fe686aeb11fbdef27faf77f55d51c1b2536"
FULL_STYLE = {
    "backend/eslint.config.mjs",
    "ios/Hadithly/Features/Settings/ReaderBrightness.swift",
    "scripts/check-design-tokens.py",
    "scripts/check-launch-site.sh",
    "scripts/check-native-palette.py",
    "scripts/quality.py",
    "scripts/test_design_tokens.py",
}
SOURCE_DIRS = ("android/", "backend/", "ios/", "scripts/", "site/", ".github/")
EXCLUDED_DIRS = ("backend/convex/_generated/", "site/assets/")
GENERATED_FILES = {
    "android/app/src/main/kotlin/com/hadithly/app/core/analytics/AnalyticsMetric.kt",
    "android/app/src/main/kotlin/com/hadithly/app/core/data/LibrarySyncWire.kt",
    "ios/Hadithly/Core/Analytics/AnalyticsMetric.swift",
}
GENERATED_WIRE_PATH = "ios/Hadithly/Core/GuestData/GuestDataModels.swift"
GENERATED_WIRE_MARKER = "// MARK: - Generated library sync wire values"
RUFF_CORRECTNESS = {
    "E902",
    "E999",
    "F404",
    "F406",
    "F407",
    "F621",
    "F622",
    "F701",
    "F702",
    "F704",
    "F706",
    "F707",
    "F722",
    "F811",
    "F821",
    "F822",
    "F823",
}
HTML_CORRECTNESS = {
    "close-order",
    "element-required-attributes",
    "no-dup-attr",
    "no-dup-id",
    "no-implicit-close",
    "no-missing-references",
    "void-content",
    "parser-error",
}
CSS_CORRECTNESS = {
    "CssSyntaxError",
    "block-no-empty",
    "color-no-invalid-hex",
    "declaration-block-no-duplicate-properties",
    "function-calc-no-unspaced-operator",
    "property-no-unknown",
    "selector-type-no-unknown",
}


@dataclass(frozen=True)
class Finding:
    path: str
    line: int
    rule: str
    message: str
    correctness: bool = False
    end_line: int | None = None


def run(command: list[str], *, cwd: Path = ROOT, capture: bool = False) -> subprocess.CompletedProcess:
    return subprocess.run(command, cwd=cwd, text=True, capture_output=capture, check=False)


def output(command: list[str], finding_exit: int = 0, *, stderr: bool = False) -> str:
    result = run(command, capture=True)
    if result.returncode not in (0, finding_exit):
        raise RuntimeError(
            f"{shlex.join(command[:4])} exited {result.returncode}\n{result.stderr or result.stdout}"
        )
    return result.stderr if stderr else result.stdout


def source_files() -> list[str]:
    paths = output(["git", "ls-files", "-z", "--cached", "--others", "--exclude-standard"]).split("\0")
    return sorted(
        {
            path
            for path in paths
            if path.startswith(SOURCE_DIRS)
            and not path.startswith(EXCLUDED_DIRS)
            and path not in GENERATED_FILES
            and not path.endswith(("/gradlew", "/gradlew.bat"))
            and (ROOT / path).is_file()
            and not (ROOT / path).is_symlink()
        }
    )


def changed_lines(base: str) -> dict[str, list[tuple[int, int]]]:
    diff = output(
        [
            "git",
            "-c",
            "core.quotePath=false",
            "diff",
            "--no-ext-diff",
            "--no-color",
            "--src-prefix=a/",
            "--dst-prefix=b/",
            "--find-renames",
            "--unified=0",
            base,
            "--",
        ]
    )
    changes = defaultdict(list)
    path = ""
    for line in diff.splitlines():
        if line.startswith("+++ "):
            path = line.removeprefix("+++ b/").removesuffix("\t")
        elif match := re.match(r"^@@ .* \+(\d+)(?:,(\d+))? @@", line):
            start = int(match[1])
            count = int(match[2] or "1")
            if count:
                changes[path].append((start, start + count - 1))
    new_paths = output(["git", "ls-files", "-z", "--others", "--exclude-standard"])
    for path in filter(None, new_paths.split("\0")):
        changes[path] = [(1, sys.maxsize)]
    return changes


def project_path(path: str) -> str:
    absolute = (ROOT / path).resolve()
    return str(absolute.relative_to(ROOT)) if absolute.is_relative_to(ROOT) else path


def report(name: str, findings: Iterable[Finding], changes: dict[str, list[tuple[int, int]]]) -> bool:
    report_dir = ROOT / ".quality-reports"
    report_dir.mkdir(exist_ok=True)
    report_path = report_dir / f"{name.lower().replace(' ', '-')}.txt"
    blocked = 0
    existing = 0
    with report_path.open("w", encoding="utf-8") as log:
        for item in findings:
            path = project_path(item.path)
            changed = any(
                item.line <= last and (item.end_line or item.line) >= first
                for first, last in changes.get(path, [])
            )
            failure = item.correctness or changed or path in FULL_STYLE
            blocked += failure
            existing += not failure
            label = "error" if failure else "existing"
            diagnostic = f"{path}:{item.line}: {label} [{item.rule}] {item.message}"
            print(diagnostic, file=log)
            if failure:
                print(diagnostic)
    print(f"{name} | {blocked} blocking, {existing} existing | {report_path.relative_to(ROOT)}", flush=True)
    return blocked == 0


def node_tool(name: str) -> str:
    return str(ROOT / "backend/node_modules/.bin" / name)


def eslint_findings(files: list[str]) -> Iterable[Finding]:
    command = [
        node_tool("eslint"),
        "--config",
        "backend/eslint.config.mjs",
        "--format",
        "json",
    ]
    for result in json.loads(output(command + files, 1)):
        for item in result["messages"]:
            yield Finding(
                result["filePath"],
                item.get("line") or 1,
                item["ruleId"] or "parser",
                item["message"],
                item["severity"] == 2,
                item.get("endLine"),
            )


def ruff_findings(files: list[str]) -> Iterable[Finding]:
    command = ["ruff", "check", "--select", "E4,E7,E9,F,I", "--output-format", "json"]
    for item in json.loads(output(command + files, 1)):
        code = item["code"]
        yield Finding(
            item["filename"],
            item["location"]["row"],
            code,
            item["message"],
            code in RUFF_CORRECTNESS or code == "invalid-syntax",
            item["end_location"]["row"],
        )


def shell_findings(files: list[str]) -> Iterable[Finding]:
    for item in json.loads(output(["shellcheck", "--format=json", *files], 1)):
        yield Finding(
            item["file"],
            item["line"],
            f"SC{item['code']}",
            item["message"],
            item["level"] == "error",
            item["endLine"],
        )


def site_findings(files: list[str], *, css: bool) -> Iterable[Finding]:
    if css:
        command = [
            node_tool("stylelint"),
            "--config",
            "backend/.stylelintrc.json",
            "--formatter",
            "json",
        ]
        groups = json.loads(output(command + files, 2, stderr=True))
    else:
        command = [node_tool("html-validate"), "--formatter", "json"]
        groups = json.loads(output(command + files, 1))
    for group in groups:
        if css:
            for item in group["warnings"] + group.get("parseErrors", []):
                rule = item.get("rule") or "CssSyntaxError"
                yield Finding(
                    group["source"],
                    item.get("line") or 1,
                    rule,
                    item["text"],
                    rule in CSS_CORRECTNESS,
                    item.get("endLine"),
                )
        else:
            for item in group["messages"]:
                rule = item["ruleId"] or "parser-error"
                yield Finding(
                    group["filePath"],
                    item["line"],
                    rule,
                    item["message"],
                    rule in HTML_CORRECTNESS,
                )


def file_digest(path: Path) -> str:
    with path.open("rb") as contents:
        return hashlib.file_digest(contents, "sha256").hexdigest()


def ktlint_jar() -> Path:
    cache = Path(os.environ.get("XDG_CACHE_HOME", Path.home() / ".cache")) / "hadithly/quality"
    cache.mkdir(parents=True, exist_ok=True)
    jar = cache / f"ktlint-{KTLINT_VERSION}.jar"
    if jar.is_file() and file_digest(jar) == KTLINT_SHA256:
        return jar

    maven = "https://repo.maven.apache.org/maven2/com/pinterest/ktlint/ktlint-cli"
    url = f"{maven}/{KTLINT_VERSION}/ktlint-cli-{KTLINT_VERSION}-all.jar"
    with tempfile.TemporaryDirectory(dir=cache) as directory:
        download = Path(directory) / jar.name
        urllib.request.urlretrieve(url, download)
        if file_digest(download) != KTLINT_SHA256:
            raise RuntimeError("ktlint download checksum mismatch")
        download.replace(jar)
    return jar


def kotlin_findings(files: list[str]) -> Iterable[Finding]:
    java = str(Path(os.environ["JAVA_HOME"]) / "bin/java") if "JAVA_HOME" in os.environ else "java"
    with tempfile.TemporaryDirectory() as directory:
        report_path = Path(directory) / "ktlint.xml"
        command = [
            java,
            "-jar",
            str(ktlint_jar()),
            "--relative",
            f"--reporter=checkstyle,output={report_path}",
        ]
        logs = output(command + files, 1)
        if not report_path.is_file():
            raise RuntimeError(f"ktlint produced no report:\n{logs}")
        results = ET.parse(report_path)
    for group in results.iter("file"):
        for item in group:
            source = item.attrib["source"]
            yield Finding(
                group.attrib["name"],
                int(item.attrib.get("line", "1")),
                source or "ktlint",
                item.attrib["message"],
                item.attrib["severity"] == "error" and source in {"", "ktlint"},
            )


def swift_findings(files: list[str]) -> Iterable[Finding]:
    command = ["xcrun", "swift-format", "lint", "--no-color-diagnostics"]
    wire = (ROOT / GENERATED_WIRE_PATH).read_text(encoding="utf-8").splitlines()
    generated_from = wire.index(GENERATED_WIRE_MARKER) + 1
    for line in output(command + files, 1, stderr=True).splitlines():
        match = re.match(r"^(.+?):(\d+):\d+: (warning|error|note): (?:\[([^\]]+)\] )?(.+)$", line)
        if match:
            path, row, level, rule, message = match.groups()
            if level == "note":
                continue
            if level == "error" or int(row) < generated_from or project_path(path) != GENERATED_WIRE_PATH:
                yield Finding(path, int(row), rule or "swift-format", message, level == "error")
        elif line.strip():
            raise RuntimeError(f"Unexpected swift-format output: {line}")


def checks(commands: list[tuple[Path, list[str]]]) -> bool:
    passed = True
    for directory, command in commands:
        print(f"\n$ {shlex.join(command)}", flush=True)
        passed &= run(command, cwd=directory).returncode == 0
    return passed


def shared_checks(files: list[str], changes: dict[str, list[tuple[int, int]]]) -> bool:
    site_tests = sorted(str(path.relative_to(ROOT)) for path in (ROOT / "tests").glob("site-*.test.mjs"))
    if not site_tests:
        raise RuntimeError("No site regression tests found")
    passed = checks(
        [
            (ROOT, ["actionlint"]),
            (ROOT, [sys.executable, "-B", "scripts/test_paid_release.py"]),
            (ROOT, [sys.executable, "scripts/test_q2_pricing.py"]),
            (ROOT, ["bash", "scripts/check-app-store-metadata.sh"]),
            (ROOT, ["bash", "scripts/check-launch-site.sh", "--source"]),
            (ROOT, ["node", "--test", *site_tests]),
            (ROOT, [sys.executable, "-B", "scripts/test_release_tooling.py"]),
            (ROOT, [sys.executable, "-B", "scripts/test_generate_ui_polish_copy.py"]),
            (ROOT, [sys.executable, "scripts/localization_audit.py", "--allow-drafts"]),
            (ROOT, [sys.executable, "scripts/generate-analytics-catalog.py", "--check"]),
            (ROOT, [sys.executable, "scripts/generate-ui-polish-copy.py", "--check"]),
            (ROOT, [sys.executable, "scripts/generate-ui-polish-copy.py", "--source", "docs/first-reading-copy.json", "--check"]),
            (ROOT, [sys.executable, "scripts/generate-ui-polish-copy.py", "--source", "docs/reader-state-copy.json", "--check"]),
            (ROOT, ["node", "scripts/generate-convex-api-local.mjs", "--bootstrap"]),
        ]
    )
    suite = [sys.executable, "scripts/generate-library-sync-wire.py", "--check", "--all-tests"]
    print(f"\n$ {shlex.join(suite)}", flush=True)
    with subprocess.Popen(suite, cwd=ROOT) as tests:
        passed &= checks([(ROOT / "backend", ["npm", "run", "typecheck"])])
        passed &= tests.wait() == 0
    passed &= report(
        "ESLint",
        eslint_findings([path for path in files if Path(path).suffix in {".ts", ".js", ".mjs", ".cjs"}]),
        changes,
    )
    passed &= report("Ruff", ruff_findings([path for path in files if path.endswith(".py")]), changes)
    passed &= report(
        "ShellCheck",
        shell_findings([path for path in files if path.endswith(".sh")]),
        changes,
    )
    html = [path for path in files if path.startswith("site/") and path.endswith(".html")]
    css = [path for path in files if path.startswith("site/") and path.endswith(".css")]
    passed &= report("HTML Validate", site_findings(html, css=False), changes)
    passed &= report("Stylelint", site_findings(css, css=True), changes)
    return passed


def android_checks(files: list[str], changes: dict[str, list[tuple[int, int]]]) -> bool:
    if not report(
        "ktlint",
        kotlin_findings([path for path in files if path.endswith((".kt", ".kts"))]),
        changes,
    ):
        return False
    return checks(
        [
            (ROOT, [sys.executable, "-B", "scripts/test_android_ui_target.py"]),
            (ROOT, [sys.executable, "-B", "scripts/test_local_convex.py"]),
            (
                ROOT / "android",
                [
                    "env",
                    "CONVEX_URL=http://127.0.0.1:3210",
                    "./gradlew",
                    "-PhadithlyQaRelease=true",
                    ":app:assembleDebug",
                    ":app:assembleRelease",
                    ":app:testDebugUnitTest",
                    ":app:lintDebug",
                    "--continue",
                ],
            )
        ]
    )


def ios_checks(
    files: list[str],
    changes: dict[str, list[tuple[int, int]]],
    args: argparse.Namespace,
) -> bool:
    if f"Build version {XCODE_BUILD}" not in output(["xcodebuild", "-version"]).splitlines():
        raise RuntimeError(f"Select Xcode 27.2 ({XCODE_BUILD}) for the pinned swift-format and iOS SDK.")
    base = [
        "xcodebuild",
        "-project",
        "Hadithly.xcodeproj",
        "-destination",
        f"platform=iOS Simulator,id={args.ios_simulator}",
    ]
    if args.ios_derived_data:
        base += ["-derivedDataPath", str(args.ios_derived_data.resolve())]
    fixture_key = "pk_test_" + base64.b64encode(b"example.invalid$").decode()
    if not report(
        "swift-format",
        swift_findings([path for path in files if path.endswith(".swift")]),
        changes,
    ):
        return False
    return checks(
        [
            (
                ROOT / "ios",
                base
                + [
                    "-scheme",
                    "LA2Verification",
                    "CODE_SIGN_IDENTITY=-",
                    "DEVELOPMENT_TEAM=",
                    f"CLERK_PUBLISHABLE_KEY={fixture_key}",
                    "CONVEX_URL=https://example.invalid",
                    "REVENUECAT_API_KEY=",
                    "DIAGNOSTICS_DSN=",
                    "-parallel-testing-enabled",
                    "NO",
                    "-only-testing:HadithlyTests",
                    "-only-testing:HadithlyUITests/ReaderSettingsUITests/testReaderBrightnessSliderResponds",
                    "-only-testing:HadithlyUITests/ReaderR5UITests/testReaderOrientationLockPreservesHadithAndRestoresPortrait",
                    "-only-testing:HadithlyUITests/ReaderR5UITests/testReaderOrientationLockWithCurl",
                    "test",
                ],
            ),
            (
                ROOT / "ios",
                base
                + [
                    "-scheme",
                    "Hadithly",
                    "-configuration",
                    "Release",
                    "CODE_SIGNING_ALLOWED=NO",
                    "ONLY_ACTIVE_ARCH=YES",
                    "build",
                ],
            ),
        ]
    )


def comparison_commit(base: str) -> str:
    commit = output(["git", "rev-parse", "--verify", "--end-of-options", f"{base}^{{commit}}"]).strip()
    if (
        run(["git", "merge-base", "--is-ancestor", STYLE_ADOPTION, "HEAD"], capture=True).returncode == 0
        and run(["git", "merge-base", "--is-ancestor", commit, STYLE_ADOPTION], capture=True).returncode == 0
    ):
        return STYLE_ADOPTION
    return commit


def main() -> int:
    parser = argparse.ArgumentParser(description="Run Hadithly's local and CI quality checks.")
    parser.add_argument("group", choices=["all", "shared", "android", "ios"], default="all", nargs="?")
    parser.add_argument(
        "--base",
        help="Git base for style enforcement. Defaults to the merge base with origin/main.",
    )
    parser.add_argument("--ios-simulator", help="UDID of the iPhone simulator to test")
    parser.add_argument(
        "--ios-derived-data",
        type=Path,
        help="Use an existing Xcode DerivedData directory",
    )
    args = parser.parse_args()
    if args.group in ("all", "ios") and not args.ios_simulator:
        parser.error("--ios-simulator is required for iOS checks")

    try:
        base = args.base or output(["git", "merge-base", "HEAD", "origin/main"]).strip()
        commit = comparison_commit(base)
        changes = changed_lines(commit)
        files = source_files()
        passed = checks(
            [
                (ROOT, [sys.executable, "scripts/check-native-palette.py"]),
                (ROOT, [sys.executable, "scripts/test_design_tokens.py"]),
                (ROOT, [sys.executable, "scripts/check-design-tokens.py", "--base", commit]),
            ]
        )
        if args.group in ("all", "shared"):
            passed &= shared_checks(files, changes)
        if args.group in ("all", "android"):
            passed &= android_checks(files, changes)
        if args.group in ("all", "ios"):
            passed &= ios_checks(files, changes, args)
    except (OSError, RuntimeError, ValueError, ET.ParseError) as exc:
        print(f"Quality check could not run: {exc}", file=sys.stderr)
        return 1
    return 0 if passed else 1


if __name__ == "__main__":
    sys.exit(main())

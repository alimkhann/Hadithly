#!/usr/bin/env python3
"""Run Hadithly checks in an isolated worktree and report one GitHub PR status."""

import argparse
import fcntl
import json
import os
import shutil
import subprocess
from contextlib import contextmanager
from pathlib import Path

from quality import GENERATED_FILES, GENERATED_WIRE_PATH

ROOT = Path(__file__).resolve().parents[1]
REPO = "alimkhann/Hadithly"
STATUS = "Hadithly local quality"
CHECKS = {
    "docs": "Documentation-only diff and whitespace checks",
    "android": "Android build, lint and unit tests",
    "ios": "iOS build, lint and tests",
    "all": "Backend, shared, Android and iOS checks",
}
DOC_READMES = {
    "backend/README.md",
    "backend/evidence_processor/README.md",
    "ios/HadithlyTests/Fixtures/README.md",
}
REGULAR_MODES = {"000000", "100644", "100755"}


def run(*command, capture=False, env=None):
    return subprocess.run(
        command, cwd=ROOT, check=True, text=True, capture_output=capture, env=env
    ).stdout


def git(*args):
    return run("git", *args, capture=True).strip()


def clean_head():
    if git("status", "--porcelain"):
        raise ValueError("Use a clean, committed issue worktree.")
    return git("rev-parse", "HEAD")


def read_candidate(number):
    pr = json.loads(run("gh", "api", f"repos/{REPO}/pulls/{number}", capture=True))
    if (
        pr["state"] != "open"
        or pr["base"]["ref"] != "main"
        or pr["head"]["repo"] is None
        or pr["head"]["repo"]["full_name"] != REPO
    ):
        raise ValueError("Select an open Hadithly branch PR targeting main.")
    head = clean_head()
    if pr["head"]["sha"] != head:
        raise ValueError("Check out the exact PR head in the issue worktree.")
    base = pr["base"]["sha"]
    if subprocess.run(
        ["git", "merge-base", "--is-ancestor", base, head], cwd=ROOT
    ).returncode != 0:
        raise ValueError("Bring the current main into the issue branch and push it.")
    return head, base


def publish(head, state, description):
    run(
        "gh", "api", "--method", "POST", f"repos/{REPO}/statuses/{head}",
        "-f", f"context={STATUS}", "-f", f"state={state}", "-f", f"description={description}",
        "--silent",
    )


def check_scope(base, head):
    raw = run("git", "diff", "--raw", "--no-renames", "-z", base, head, capture=True)
    if not raw:
        raise ValueError("The PR has no changes against main.")
    fields = raw.removesuffix("\0").split("\0")
    platforms = set()
    for details, path in zip(fields[::2], fields[1::2], strict=True):
        modes = set(details.removeprefix(":").split()[:2])
        if not modes <= REGULAR_MODES or path in GENERATED_FILES or path == GENERATED_WIRE_PATH:
            return "all"
        if (
            path.endswith(".md")
            and "100755" not in modes
            and (
                "/" not in path or path.startswith(("docs/", ".agents/skills/")) or path in DOC_READMES
            )
        ):
            continue
        platform = path.partition("/")[0]
        if platform not in {"android", "ios"}:
            return "all"
        platforms.add(platform)
    if not platforms:
        return "docs"
    return platforms.pop() if len(platforms) == 1 else "all"


def configure_fixtures(scope):
    fixtures = []
    blocked = []
    if scope in {"all", "android"}:
        fixtures.append("android/secrets.properties")
        blocked.extend(("android/production.secrets.properties", "android/app/google-services.json"))
    if scope in {"all", "ios"}:
        fixtures.append("ios/Secrets.xcconfig")
        blocked.append("ios/ProductionSecrets.xcconfig")
    for name in blocked:
        if (ROOT / name).exists():
            raise ValueError(f"Use a fixture-only issue worktree without {name}.")
    for name in fixtures:
        target = ROOT / name
        example = target.with_name(f"{target.name}.example")
        if target.exists():
            if target.read_bytes() != example.read_bytes():
                raise ValueError(f"Use placeholder configuration in {name}.")
        else:
            shutil.copyfile(example, target)


@contextmanager
def check_lock(name, busy_message):
    lock_dir = Path.home() / "Library" / "Caches" / "Hadithly"
    lock_dir.mkdir(parents=True, exist_ok=True)
    with (lock_dir / name).open("a") as file:
        try:
            fcntl.flock(file, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError as error:
            raise ValueError(busy_message) from error
        yield


def run_quality(scope, base, args):
    if scope in {"all", "ios"} and not args.ios_simulator:
        raise ValueError("Pass --ios-simulator for iOS and full quality checks.")
    with check_lock("local-ci.lock", "Another Hadithly local quality run holds the device lock."):
        configure_fixtures(scope)
        build_variables = (
            "HOME", "PATH", "TMPDIR", "USER", "LANG", "ANDROID_HOME", "ANDROID_SDK_ROOT",
            "DEVELOPER_DIR", "GRADLE_USER_HOME", "UV_CACHE_DIR",
        )
        env = {key: os.environ[key] for key in build_variables if key in os.environ}
        command = ["uv", "run", "--script", "scripts/quality.py", scope, "--base", base]
        if scope in {"all", "android"}:
            env["JAVA_HOME"] = run("/usr/libexec/java_home", "-v", "21", capture=True).strip()
        if scope in {"all", "ios"}:
            command.extend(["--ios-simulator", args.ios_simulator])
            if args.ios_derived_data:
                command.extend(["--ios-derived-data", str(args.ios_derived_data.resolve())])
        run("npm", "ci", "--prefix", "backend", env=env)
        if scope != "all":
            run("python3", "scripts/localization_audit.py", "--allow-drafts", env=env)
            run("node", "scripts/generate-convex-api-local.mjs", "--bootstrap", env=env)
            run(
                "npm", "--prefix", "backend", "test", "--", "convex/evidenceCases.test.ts",
                "-t", "consumer source contains no operator endpoint or route", env=env,
            )
        run(*command, env=env)


def verify(args):
    head, base = read_candidate(args.pr)
    scope = check_scope(base, head)
    if args.full:
        scope = "all"
    description = CHECKS[scope]
    with check_lock(f"local-ci-{head}.lock", "Local quality is already running for this head."):
        print(f"Running {description} for {head} against {base}.", flush=True)

        publish(head, "pending", f"{description} running locally.")
        try:
            run("git", "diff", "--check", base, head)
            if scope != "docs":
                run_quality(scope, base, args)
            if read_candidate(args.pr) != (head, base):
                raise ValueError("The PR head or main changed during verification.")
        except (OSError, subprocess.CalledProcessError, ValueError, KeyboardInterrupt):
            publish(head, "failure", "Local quality failed, was interrupted, or became stale.")
            raise
        publish(head, "success", f"{description} passed locally.")
        print(f"Reported {STATUS} for {head} against {base}.", flush=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--pr", type=int, required=True, help="GitHub pull request number")
    parser.add_argument("--ios-simulator", help="iPhone 18 Pro simulator UDID for iOS checks")
    parser.add_argument("--full", action="store_true", help="Run the full quality suite")
    parser.add_argument("--ios-derived-data", type=Path, help="Optional local Xcode build cache")
    args = parser.parse_args()
    try:
        verify(args)
    except (OSError, subprocess.CalledProcessError, ValueError, KeyboardInterrupt) as error:
        parser.exit(1, f"Hadithly local quality could not complete. {error}\n")


if __name__ == "__main__":
    main()

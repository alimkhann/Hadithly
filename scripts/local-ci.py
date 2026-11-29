#!/usr/bin/env python3
"""Run Hadithly checks in an isolated worktree and report one GitHub PR status."""

import argparse
import fcntl
import json
import os
import shutil
import subprocess
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
REPO = "alimkhann/Hadithly"
STATUS = "Hadithly local quality"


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


def configure_fixtures():
    for name in (
        "android/production.secrets.properties",
        "android/app/google-services.json",
        "ios/ProductionSecrets.xcconfig",
    ):
        if (ROOT / name).exists():
            raise ValueError(f"Use a fixture-only issue worktree without {name}.")
    for name in ("android/secrets.properties", "ios/Secrets.xcconfig"):
        target = ROOT / name
        example = target.with_name(f"{target.name}.example")
        if target.exists():
            if target.read_bytes() != example.read_bytes():
                raise ValueError(f"Use placeholder configuration in {name}.")
        else:
            shutil.copyfile(example, target)


def verify(args):
    head, base = read_candidate(args.pr)
    configure_fixtures()
    java_home = run("/usr/libexec/java_home", "-v", "21", capture=True).strip()
    build_variables = (
        "HOME", "PATH", "TMPDIR", "USER", "LANG", "ANDROID_HOME", "ANDROID_SDK_ROOT",
        "DEVELOPER_DIR", "GRADLE_USER_HOME", "UV_CACHE_DIR",
    )
    env = {key: os.environ[key] for key in build_variables if key in os.environ}
    env["JAVA_HOME"] = java_home
    command = [
        "uv", "run", "--script", "scripts/quality.py", "--base", base,
        "--ios-simulator", args.ios_simulator,
    ]
    if args.ios_derived_data:
        command.extend(["--ios-derived-data", str(args.ios_derived_data.resolve())])

    publish(head, "pending", "Checking the current PR head locally.")
    try:
        run("npm", "ci", "--prefix", "backend", env=env)
        run(*command, env=env)
        if read_candidate(args.pr) != (head, base):
            raise ValueError("The PR head or main changed during verification.")
    except (OSError, subprocess.CalledProcessError, ValueError, KeyboardInterrupt):
        publish(head, "failure", "Local quality failed, was interrupted, or became stale.")
        raise
    publish(head, "success", "Backend, shared, Android and iOS checks passed locally.")
    print(f"Reported {STATUS} for {head} against {base}.", flush=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--pr", type=int, required=True, help="GitHub pull request number")
    parser.add_argument("--ios-simulator", required=True, help="iPhone 18 Pro simulator UDID")
    parser.add_argument("--ios-derived-data", type=Path, help="Optional local Xcode build cache")
    args = parser.parse_args()
    try:
        lock_dir = Path.home() / "Library" / "Caches" / "Hadithly"
        lock_dir.mkdir(parents=True, exist_ok=True)
        with (lock_dir / "local-ci.lock").open("a") as file:
            fcntl.flock(file, fcntl.LOCK_EX | fcntl.LOCK_NB)
            verify(args)
    except BlockingIOError:
        parser.exit(1, "Another Hadithly local quality run holds the device lock.\n")
    except (OSError, subprocess.CalledProcessError, ValueError, KeyboardInterrupt) as error:
        parser.exit(1, f"Hadithly local quality could not complete. {error}\n")


if __name__ == "__main__":
    main()

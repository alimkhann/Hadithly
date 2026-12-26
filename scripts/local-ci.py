#!/usr/bin/env python3
"""Run Hadithly checks in an isolated worktree and report one GitHub PR status."""

import argparse
import fcntl
import json
import os
import re
import shutil
import subprocess
import sys
from contextlib import contextmanager
from pathlib import Path, PurePosixPath
from urllib.parse import unquote, urlsplit
from xml.etree import ElementTree

ROOT = Path(__file__).resolve().parents[1]
REPO = "alimkhann/Hadithly"
STATUS = "Hadithly local quality"
CHECKS = {
    "docs": "Docs diff, whitespace and new local links passed. App builds, unit and simulator tests skipped for documentation.",
    "instructions": "Instruction consistency passed. App builds, unit and simulator tests skipped for instructions.",
    "copy": "Plain localized text and catalog audit passed. No app builds or simulator tests ran.",
    "workflow": "Workflow links, lint, runner tests and GitHub gate passed. App and simulator checks skipped for local tooling.",
    "corpus-audit": "Corpus audit fixtures, matrix consistency, lint and GitHub gate passed. Native and backend builds skipped for research only.",
    "backend-tests": "Selected backend regressions and typecheck passed. Native suites skipped because only backend tests changed.",
    "android": "Android quality, localization and privacy guard passed. iOS and full backend suites skipped for Android-only scope.",
    "ios": "iOS quality, localization and privacy guard passed. Android and full backend suites skipped for iOS-only scope.",
    "all": "Backend, shared, Android and iOS quality passed. All quality suites ran.",
}
DOC_READMES = {"backend/README.md", "backend/evidence_processor/README.md"}
WORKFLOW_FILES = {".coderabbit.yaml", "scripts/local-ci.py", "scripts/test_local_ci.py"}
BACKEND_LOCK = "backend/package-lock.json"
NPM_ARTIFACT = re.compile(r"https://registry\.npmjs\.org/[^?#\\\s]+")
SHA512_INTEGRITY = re.compile(r"sha512-[A-Za-z0-9+/]{85}[AQgw]==")
CORPUS_AUDIT_ROOT = "docs/evidence/HAD-57/"
CORPUS_AUDIT_SCRIPTS = {
    "audit.py", "baseline.py", "download.py", "test_audit.py", "convert_quranlab.py",
    "extract_books.py", "extract_wrappers.py", "extract_regional.py", "extract_graph.py",
}
CORPUS_AUDIT_EVIDENCE = {
    "books.json", "wrappers.json", "regional.json", "graph.json", "coverage.json",
    "language-collection.csv",
}
SENSITIVE_PATH_TERMS = (
    "auth", "clerk", "session", "account", "privacy", "entitlement", "offline",
    "evidence", "license", "payment", "purchase", "release", "signing", "androidmanifest",
    "credential", "security", "permission", "librarysync", "linkrouter", "attest", "integrity",
)
SHARED_NATIVE_OWNERS = (
    "ios/Hadithly/App/",
    "ios/Hadithly/Core/GuestData/",
    "ios/Hadithly/Core/Saved/",
    "android/app/src/main/kotlin/com/hadithly/app/core/data/",
    "android/app/src/main/kotlin/com/hadithly/app/HadithlyApplication.kt",
    "android/app/src/main/kotlin/com/hadithly/app/MainActivity.kt",
)
LINK = re.compile(r"\[[^\]]+\]\(([^()\s]+)\)")
REGULAR_MODES = {"000000", "100644", "100755"}
IOS_COPY_CATALOG = "ios/Hadithly/Localizable.xcstrings"
ANDROID_COPY_CATALOG = re.compile(r"android/app/src/main/res/values(?:-[a-zA-Z0-9+]+)?/strings\.xml")
IOS_COPY_KEYS = frozenset({
    "Today", "Library", "Saved", "Settings", "Appearance", "Reading", "Text size",
    "Collections", "Contents", "Search", "page",
})
ANDROID_COPY_KEYS = frozenset({
    "app_today", "app_library", "app_saved", "app_settings", "settings_appearance", "settings_reading",
    "settings_arabic_type_size", "settings_reading_type",
})


def run(*command, capture=False, env=None):
    return subprocess.run(
        command, cwd=ROOT, check=True, text=True, capture_output=capture, env=env
    ).stdout


def git(*args):
    return run("git", *args, capture=True).strip()


OWNER_COMMIT_EMAIL = "74613123+alimkhann@users.noreply.github.com"
ALLOWED_COMMITTERS = {OWNER_COMMIT_EMAIL, "noreply@github.com"}
COAUTHOR_LINE = re.compile(r"^\s*co-authored-by\s*:", re.IGNORECASE | re.MULTILINE)


IDENTITY_FORMAT = "--format=%H%x00%ae%x00%ce%x00%B"
OBJECT_ID = re.compile(r"[0-9a-f]{40}|[0-9a-f]{64}")


def check_squash_message(message, source="Squash message"):
    if COAUTHOR_LINE.search(message):
        raise ValueError(f"{source}: omit Co-authored-by from Hadithly commit messages.")


def check_identity_records(raw, *, expected_count=None):
    fields = raw.split("\0")
    if fields.pop() or len(fields) % 4:
        raise ValueError("Malformed Git identity metadata.")
    if expected_count is not None and len(fields) != 4 * expected_count:
        raise ValueError("Expected exactly one merged commit.")
    for sha, author, committer, message in zip(*[iter(fields)] * 4, strict=True):
        check_squash_message(message, sha)
        if author != OWNER_COMMIT_EMAIL or committer not in ALLOWED_COMMITTERS:
            raise ValueError(f"{sha}: use the repository-approved commit identity.")


def check_commit_identity(base, head):
    raw = run("git", "--no-replace-objects", "log", "-z", IDENTITY_FORMAT,
              f"{base}..{head}", "--", capture=True)
    check_identity_records(raw)


def verify_squash_identity(sha, reviewed_tree):
    if not OBJECT_ID.fullmatch(sha) or not OBJECT_ID.fullmatch(reviewed_tree):
        raise ValueError("Pass the full fetched squash SHA and previously recorded reviewed tree ID.")
    raw = run("git", "--no-replace-objects", "show", "-s", "-z", IDENTITY_FORMAT,
              f"{sha}^{{commit}}", "--", capture=True)
    check_identity_records(raw, expected_count=1)
    actual_tree = run("git", "--no-replace-objects", "rev-parse", f"{sha}^{{tree}}", capture=True).strip()
    if actual_tree != reviewed_tree:
        raise ValueError(f"{sha}: merged tree does not match the reviewed tree.")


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


def is_plain_copy(previous, revised):
    return all(
        isinstance(value, str)
        and bool(value)
        and value.isprintable()
        and value == value.strip()
        and not re.search(r"""[%\\<>"'@]|://|^\?""", value)
        for value in (previous, revised)
    )


def unique_json_object(pairs):
    obj = dict(pairs)
    if len(obj) != len(pairs):
        raise ValueError("Duplicate catalog key.")
    return obj


def ios_plain_copy(previous, revised):
    old, new = (json.loads(content, object_pairs_hook=unique_json_object) for content in (previous, revised))
    edits = 0
    for key, entry in old["strings"].items():
        for locale, localized in entry.get("localizations", {}).items():
            old_unit = localized.get("stringUnit", {})
            new_unit = new["strings"].get(key, {}).get("localizations", {}).get(locale, {}).get("stringUnit", {})
            before, after = old_unit.get("value"), new_unit.get("value")
            if key in IOS_COPY_KEYS and before != after and is_plain_copy(before, after):
                new_unit["value"] = before
                edits += 1
    return edits > 0 and json.dumps(old, sort_keys=True, allow_nan=False) == json.dumps(
        new, sort_keys=True, allow_nan=False,
    )


def android_plain_copy(previous, revised):
    directives = r"<\?.*?\?>|<!--.*?-->"
    before, after = (re.findall(directives, content, re.DOTALL) for content in (previous, revised))
    if before != after or any("<!" in re.sub(directives, "", content, flags=re.DOTALL) for content in (previous, revised)):
        return False
    old, new = (
        ElementTree.fromstring(content, parser=ElementTree.XMLParser(
            target=ElementTree.TreeBuilder(insert_comments=True, insert_pis=True),
        ))
        for content in (previous, revised)
    )
    if old.tag != "resources" or new.tag != "resources" or len(old) != len(new):
        return False
    edits = 0
    for before, after in zip(old, new, strict=True):
        key = before.get("name", "")
        if (
            key in ANDROID_COPY_KEYS and before.tag == after.tag == "string" and before.attrib == after.attrib
            and before.get("translatable") != "false" and len(before) == len(after) == 0
            and before.text != after.text and is_plain_copy(before.text, after.text)
        ):
            after.text = before.text
            edits += 1
    return edits > 0 and ElementTree.tostring(old) == ElementTree.tostring(new)


def is_plain_copy_edit(base, head, path):
    try:
        previous, revised = (run("git", "show", f"{ref}:{path}", capture=True) for ref in (base, head))
        compare = ios_plain_copy if path == IOS_COPY_CATALOG else android_plain_copy
        return compare(previous, revised)
    except (AttributeError, KeyError, TypeError, ValueError, ElementTree.ParseError):
        return False


def check_scope(base, head):
    from quality import GENERATED_FILES, GENERATED_WIRE_PATH

    raw = run("git", "diff", "--raw", "--no-renames", "-z", base, head, capture=True)
    if not raw:
        raise ValueError("The PR has no changes against main.")
    fields = raw.removesuffix("\0").split("\0")
    scopes = set()
    copy_platforms = set()
    instructions = False
    for details, path in zip(fields[::2], fields[1::2], strict=True):
        old_mode, new_mode, _, _, change = details.removeprefix(":").split()
        modes = {old_mode, new_mode}
        if not modes <= REGULAR_MODES or path in GENERATED_FILES or path == GENERATED_WIRE_PATH:
            return "all"
        if path in WORKFLOW_FILES and new_mode == "100644" and change in {"A", "M"}:
            scopes.add("workflow")
            continue
        if (
            path.startswith(CORPUS_AUDIT_ROOT) and new_mode == "100644" and change in {"A", "M"}
            and path.removeprefix(CORPUS_AUDIT_ROOT) in CORPUS_AUDIT_SCRIPTS | CORPUS_AUDIT_EVIDENCE
        ):
            scopes.add("corpus-audit")
            continue
        if (
            path.endswith(".md")
            and "100755" not in modes
            and ("/" not in path or path.startswith(("docs/", ".agents/skills/")) or path in DOC_READMES)
        ):
            instructions |= path == "AGENTS.md" or path.startswith(("docs/agents/", ".agents/skills/"))
            continue
        if (
            old_mode == new_mode == "100644" and change == "M"
            and (path == IOS_COPY_CATALOG or ANDROID_COPY_CATALOG.fullmatch(path))
            and is_plain_copy_edit(base, head, path)
        ):
            copy_platforms.add(path.partition("/")[0])
            continue
        if path.startswith(SHARED_NATIVE_OWNERS) or any(term in path.lower() for term in SENSITIVE_PATH_TERMS):
            return "all"
        if path.startswith("backend/convex/") and path.endswith(".test.ts") and change in {"A", "M"}:
            scopes.add("backend-tests")
            continue
        platform = path.partition("/")[0]
        if platform not in {"android", "ios"}:
            return "all"
        scopes.add(platform)
    if not scopes:
        if copy_platforms:
            return "copy"
        return "instructions" if instructions else "docs"
    scopes.update(copy_platforms)
    if "corpus-audit" in scopes and scopes <= {"workflow", "corpus-audit"}:
        return "corpus-audit"
    return scopes.pop() if len(scopes) == 1 else "all"


def github_heading_anchors(content):
    suffixes = {}
    fence = None
    for line in content.splitlines():
        marker = re.fullmatch(r" {0,3}(`{3,}|~{3,})(.*)", line)
        if fence is not None:
            if marker and marker[1].startswith(fence) and not marker[2].strip():
                fence = None
            continue
        if marker and (marker[1][0] == "~" or "`" not in marker[2]):
            fence = marker[1]
            continue
        heading = re.fullmatch(r"#{1,6} +(.+)", line)
        if not heading:
            continue
        base = re.sub(r"[^\w -]", "", heading[1]).strip().lower().replace(" ", "-")
        anchor = base
        while anchor in suffixes:
            suffixes[base] += 1
            anchor = f"{base}-{suffixes[base]}"
        suffixes[anchor] = 0
    return suffixes.keys()


def added_document_links(base, head):
    diff = run(
        "git", "diff", "--raw", "-z", "--patch", "--no-color", "--no-ext-diff",
        "--no-renames", "--diff-filter=AM", "--unified=0", base, head, "--", "*.md", capture=True,
    )
    if not diff:
        return
    records, separator, patches = diff.partition("\0\0")
    if not separator:
        raise ValueError("Missing Markdown diff records.")
    names = records.split("\0")[1::2]
    for name, patch in zip(names, re.split(r"^diff --git ", patches, flags=re.MULTILINE)[1:], strict=True):
        for line in patch.split("\n"):
            if not line.startswith("+") or line.startswith("+++ "):
                continue
            for link in LINK.findall(line):
                parts = urlsplit(link)
                if parts.scheme or parts.netloc or parts.path.startswith("/"):
                    continue
                relative = PurePosixPath(name).parent / unquote(parts.path) if parts.path else name
                target = os.path.normpath(relative)
                if "\0" in target:
                    raise ValueError(f"{name} links to an invalid repository path {link}.")
                ref = f"{head}:{target}" if target != "." else f"{head}^{{tree}}"
                anchor = unquote(parts.fragment) if target.endswith(".md") else ""
                yield name, link, ref, anchor


def check_document_links(base, head):
    links = list(added_document_links(base, head))
    if not links:
        return
    refs = list(dict.fromkeys(ref for _, _, ref, _ in links))
    types = subprocess.run(
        ["git", "cat-file", "-Z", "--batch-check=%(objecttype)"],
        input="\0".join(refs) + "\0", cwd=ROOT, text=True, capture_output=True, check=True,
    ).stdout.removesuffix("\0").split("\0")
    present = {ref for ref, kind in zip(refs, types, strict=True) if kind in {"blob", "tree"}}
    headings = {}
    for name, link, ref, anchor in links:
        if ref not in present:
            raise ValueError(f"{name} links to missing repository path {link}.")
        if anchor:
            if ref not in headings:
                headings[ref] = github_heading_anchors(run("git", "show", ref, capture=True))
            if anchor not in headings[ref]:
                raise ValueError(f"{name} links to missing Markdown heading {link}.")


def check_backend_lock(base, head):
    """Reject unexpected dependency origins before any backend install."""
    if not run("git", "diff", "--name-only", "-z", base, head, "--", BACKEND_LOCK, capture=True):
        return
    lock = json.loads(run("git", "show", f"{head}:{BACKEND_LOCK}", capture=True))
    entries = lock.get("packages") if isinstance(lock, dict) else None
    if (
        not isinstance(entries, dict)
        or lock.get("lockfileVersion") != 3
        or not isinstance(entries.get(""), dict)
        or len(entries) < 2
    ):
        raise ValueError("Backend must use a populated npm v3 lockfile.")
    for name, package in entries.items():
        if name == "":
            continue
        if (
            not isinstance(package, dict)
            or not NPM_ARTIFACT.fullmatch(str(package.get("resolved", "")))
            or not SHA512_INTEGRITY.fullmatch(str(package.get("integrity", "")))
        ):
            raise ValueError(f"{name} must resolve from registry.npmjs.org with SHA-512 integrity.")


def check_environment():
    names = (
        "HOME", "PATH", "TMPDIR", "USER", "LANG", "LC_ALL", "ANDROID_HOME", "ANDROID_SDK_ROOT",
        "ANDROID_USER_HOME", "DEVELOPER_DIR", "GRADLE_USER_HOME", "UV_CACHE_DIR",
    )
    env = {name: os.environ[name] for name in names if name in os.environ}
    env["PYTHONDONTWRITEBYTECODE"] = "1"
    return env


def run_workflow_checks():
    env = check_environment()
    run("python3", "-B", "scripts/test_local_ci.py", env=env)
    run(
        "uvx", "--from", "ruff==0.14.14", "ruff", "check", "--select", "E4,E7,E9,F,I",
        "scripts/local-ci.py", "scripts/test_local_ci.py", env=env,
    )
    protection = json.loads(run("gh", "api", f"repos/{REPO}/branches/main/protection", capture=True))
    required = protection.get("required_status_checks") or {}
    if not required.get("strict") or STATUS not in required.get("contexts", []):
        raise ValueError("Main must require strict Hadithly local quality.")


def run_backend_regressions(base, head):
    paths = run("git", "diff", "--name-only", "-z", base, head, "--", "backend/convex", capture=True)
    tests = [path.removeprefix("backend/") for path in paths.split("\0") if path.endswith(".test.ts")]
    if not tests:
        raise ValueError("No backend regression files matched the diff.")
    env = check_environment()
    run("npm", "ci", "--prefix", "backend", env=env)
    run("node", "scripts/generate-convex-api-local.mjs", "--bootstrap", env=env)
    run("npm", "--prefix", "backend", "run", "typecheck", env=env)
    run("npm", "--prefix", "backend", "test", "--", *tests, env=env)


def run_corpus_audit_checks():
    run_workflow_checks()
    env = check_environment()
    run("python3", "-B", f"{CORPUS_AUDIT_ROOT}test_audit.py", env=env)
    run(
        "uvx", "--from", "ruff==0.14.14", "ruff", "check", "--select", "E4,E7,E9,F,I",
        *(f"{CORPUS_AUDIT_ROOT}{name}" for name in sorted(CORPUS_AUDIT_SCRIPTS)), env=env,
    )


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


def android_java_home():
    if sys.platform == "darwin":
        return run("/usr/libexec/java_home", "-v", "21", capture=True).strip()
    home = os.environ.get("JAVA_HOME")
    javac = Path(home) / "bin/javac" if home else None
    if not javac or not re.match(r"javac 21(?:\.|$)", run(str(javac), "-version", capture=True).strip()):
        raise ValueError("Set JAVA_HOME to JDK 21 for Android quality checks.")
    return home


def require_current(pr, candidate):
    if read_candidate(pr) != candidate:
        raise ValueError("The PR head or main changed during verification.")


def check_ios_destination(simulator, env):
    from quality import XCODE_BUILD

    version = run("xcodebuild", "-version", capture=True, env=env)
    if f"Build version {XCODE_BUILD}" not in version.splitlines():
        raise ValueError(f"Select Xcode build {XCODE_BUILD} before running iOS quality.")
    listing = run("xcrun", "simctl", "list", "devices", "available", "--json", capture=True, env=env)
    if not any(
        device.get("udid", "").lower() == simulator.lower()
        for runtime, devices in json.loads(listing).get("devices", {}).items()
        if ".iOS-" in runtime
        for device in devices
    ):
        raise ValueError("Choose an available iOS simulator UDID with xcrun simctl list devices available.")


def run_quality(scope, candidate, args):
    _, base = candidate
    groups = ("shared", "android", "ios") if scope == "all" else (scope,)
    if "ios" in groups and not args.ios_simulator:
        raise ValueError("Pass --ios-simulator for iOS and full quality checks.")
    with check_lock("local-ci.lock", "Another Hadithly local quality run holds the device lock."):
        configure_fixtures(scope)
        env = check_environment()
        if "ios" in groups:
            check_ios_destination(args.ios_simulator, env)
        if "android" in groups:
            env["JAVA_HOME"] = android_java_home()
        run("npm", "ci", "--prefix", "backend", env=env)
        if scope != "all":
            run("python3", "scripts/localization_audit.py", "--allow-drafts", env=env)
            run("node", "scripts/generate-convex-api-local.mjs", "--bootstrap", env=env)
            run(
                "npm", "--prefix", "backend", "test", "--", "convex/evidenceCases.test.ts",
                "-t", "consumer source contains no operator endpoint or route", env=env,
            )
        for index, group in enumerate(groups):
            if index:
                require_current(args.pr, candidate)
            command = ["uv", "run", "--script", "scripts/quality.py", group, "--base", base]
            if group == "shared":
                workers = max(1, min(4, (os.cpu_count() or 2) - 1))
                run(*command, env={**env, "VITEST_MAX_WORKERS": str(workers)})
                continue
            if group == "ios":
                command.extend(["--ios-simulator", args.ios_simulator])
                if args.ios_derived_data:
                    command.extend(["--ios-derived-data", str(args.ios_derived_data.resolve())])
            run(*command, env=env)


def verify(args):
    candidate = read_candidate(args.pr)
    head, base = candidate
    changed_scope = check_scope(base, head)
    scope = changed_scope
    if args.full:
        scope = "all"
    description = CHECKS[scope]
    with check_lock(f"local-ci-{head}.lock", "Local quality is already running for this head."):
        print(f"Scope {scope} for {head} against {base}.", flush=True)
        publish(head, "pending", f"Local verification running for {scope} scope.")
        try:
            check_commit_identity(base, head)
            run("git", "diff", "--check", base, head)
            check_document_links(base, head)
            check_backend_lock(base, head)
            if scope == "copy":
                run("python3", "-B", "scripts/localization_audit.py", "--allow-drafts", env=check_environment())
            elif scope == "workflow":
                run_workflow_checks()
            elif scope == "corpus-audit":
                run_corpus_audit_checks()
            elif scope == "backend-tests":
                run_backend_regressions(base, head)
            elif scope in {"all", "android", "ios"}:
                if scope == "all":
                    if changed_scope == "corpus-audit":
                        run_corpus_audit_checks()
                    else:
                        run_workflow_checks()
                run_quality(scope, candidate, args)
            require_current(args.pr, candidate)
        except (OSError, subprocess.CalledProcessError, ValueError, KeyboardInterrupt):
            publish(head, "failure", "Local quality failed, was interrupted, or became stale.")
            raise
        publish(head, "success", description)
        print(f"Reported {STATUS}. {description}", flush=True)


def main():
    sys.dont_write_bytecode = True
    parser = argparse.ArgumentParser(description=__doc__)
    action = parser.add_mutually_exclusive_group(required=True)
    action.add_argument("--pr", type=int, help="GitHub pull request number")
    action.add_argument("--check-squash-message", type=Path, metavar="FILE")
    action.add_argument("--verify-squash", nargs=2, metavar=("COMMIT_SHA", "REVIEWED_TREE"))
    parser.add_argument("--ios-simulator", help="iPhone 18 Pro simulator UDID for iOS checks")
    parser.add_argument("--full", action="store_true", help="Run the full quality suite")
    from quality import XCODE_BUILD

    cache = parser.add_mutually_exclusive_group()
    cache.add_argument(
        "--ios-derived-data", type=Path,
        default=Path.home() / "Library" / "Caches" / "Hadithly" / f"DerivedData-{XCODE_BUILD}",
        help="Override the local CI cache for this Xcode build",
    )
    cache.add_argument(
        "--ios-worktree-cache", dest="ios_derived_data", action="store_const", const=None,
        help="Use Xcode's default per-project DerivedData location",
    )
    args = parser.parse_args()
    try:
        if args.check_squash_message is not None:
            message = args.check_squash_message.read_text(encoding="utf-8")
            check_squash_message(message)
            title, _, after_title = message.partition("\n")
            if not title.strip():
                raise ValueError("Squash message must include a non-blank title.")
            if after_title.partition("\n")[0].strip():
                raise ValueError("Squash message must have a blank line between the title and body.")
            print("Explicit squash message passed.")
        elif args.verify_squash is not None:
            verify_squash_identity(*args.verify_squash)
            print("Fetched squash identity, message and reviewed tree passed.")
        else:
            verify(args)
    except (OSError, subprocess.CalledProcessError, ValueError, KeyboardInterrupt) as error:
        parser.exit(1, f"Hadithly local quality could not complete. {error}\n")


if __name__ == "__main__":
    main()

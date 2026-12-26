#!/usr/bin/env python3
"""Run Hadithly checks in an isolated worktree and report one GitHub PR status."""

import argparse
import fcntl
import hashlib
import json
import os
import re
import shutil
import subprocess
import sys
from contextlib import contextmanager
from datetime import UTC, datetime, timedelta
from pathlib import Path, PurePosixPath
from urllib.parse import parse_qs, quote, unquote, urlencode, urlsplit
from urllib.request import HTTPRedirectHandler, ProxyHandler, Request, build_opener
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
SPLIT_PROJECT_ID = "f15769a0-8b2d-43fc-a615-da89b585dc9f"
SPLIT_PROJECT_SLUG = "gh/alimkhann/Hadithly"
SPLIT_CONFIG_BRANCH = "dot/circleci-proof-20261226"
SPLIT_CONFIG_PATH = ".circleci/config.yml"
SPLIT_WORKFLOW = "hadithly_split_proof"
SPLIT_GROUPS = ("shared", "android", "ios")
SPLIT_GATE_PATHS = (
    ".circleci", ".github", "scripts", ".npmrc", ".editorconfig", ".swift-format",
    "package.json", "package-lock.json", "backend/package.json", "backend/package-lock.json", "backend/.npmrc",
    "backend/eslint.config.mjs", "backend/tsconfig.json", "backend/convex/tsconfig.json", "backend/vitest.config.*",
    "site/package.json", "site/package-lock.json", "tests/package.json",
    "android/build.gradle.kts", "android/settings.gradle.kts", "android/app/build.gradle.kts",
    "android/gradle", "android/gradle.properties", "android/gradlew", "android/gradlew.bat",
    "ios/project.yml", "ios/Hadithly.xcodeproj", "ios/Package.swift", "ios/Package.resolved", "ios/*.xcconfig*",
)
SPLIT_APPROVED_CONFIG = {
    "definition": "a7b7a083-46cb-5b51-aae4-23e91bb86328",
    "revision": "fe5c369b173a4f6640c5c4aec56e041c25ef1afd",
    "source_sha256": "276e4d3703aea732b3e01e7fc07c5775f64eeed43059f4dcdbf7205fb76846fc",
    "compiled_sha256": "0396d92906ffe67650dd651f42075d85da8b8214ecd8509d338eaeb31843c07d",
    "compiled_bindings": 3,
    "step_command_sha256": {
        "shared": "644076104dcaee9f9774f23c79af35b70123bcac07255a972ad65bb8cd1a7c5a",
        "android": "644076104dcaee9f9774f23c79af35b70123bcac07255a972ad65bb8cd1a7c5a",
        "ios": "cffb7c51153c7287256772a9afc9d684b1e1ed69b8572db96fde86132150eb67",
    },
}
SPLIT_UUID = re.compile(r"[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}")
SPLIT_SHA = re.compile(r"[0-9a-f]{40}")
SPLIT_SHA256 = re.compile(r"[0-9a-f]{64}")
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


def split_require(condition, message):
    if not condition:
        raise ValueError(message)


def split_id(value, pattern):
    return isinstance(value, str) and pattern.fullmatch(value) is not None


def split_pins():
    pins = SPLIT_APPROVED_CONFIG
    split_require(
        set(pins) == {"definition", "revision", "source_sha256", "compiled_sha256", "compiled_bindings",
                      "step_command_sha256"}
        and split_id(pins.get("definition"), SPLIT_UUID)
        and split_id(pins.get("revision"), SPLIT_SHA)
        and all(split_id(pins.get(key), SPLIT_SHA256) for key in ("source_sha256", "compiled_sha256"))
        and type(pins.get("compiled_bindings")) is int and pins["compiled_bindings"] == 3
        and isinstance(pins.get("step_command_sha256"), dict)
        and set(pins["step_command_sha256"]) == set(SPLIT_GROUPS)
        and all(split_id(digest, SPLIT_SHA256) for digest in pins["step_command_sha256"].values()),
        "Split CI has no independently approved immutable configuration.",
    )
    return pins


class RejectCircleRedirect(HTTPRedirectHandler):
    def redirect_request(self, *args, **kwargs):
        return None


def circleci_reader(token):
    split_require(isinstance(token, str) and token and not any(c.isspace() for c in token),
                  "A dedicated CircleCI read token is required.")
    opener = build_opener(ProxyHandler({}), RejectCircleRedirect())

    def fetch(path, body=None):
        method = "GET"
        payload = None
        if path == "v3/runs/search":
            split_require(
                isinstance(body, dict) and set(body) == {"scope", "filter", "order_by", "page", "include"}
                and body["scope"].get("project_ids") == [SPLIT_PROJECT_ID]
                and set(body["scope"]) == {"project_ids", "from", "to"}
                and timedelta(0) < split_time(body["scope"]["to"]) - split_time(body["scope"]["from"]) <= timedelta(minutes=2)
                and re.fullmatch(r"pipeline.number == [1-9][0-9]*", body["filter"])
                and body["order_by"] == "" and body["page"] == {"limit": 1, "cursor": ""}
                and body["include"] == ["workflows.jobs", "workflows.pending_approvals"],
                "Unexpected CircleCI run search scope.",
            )
            method, payload = "POST", json.dumps(body).encode()
            route, auth = path, {"Authorization": f"Bearer {token}", "Content-Type": "application/json"}
        elif path.startswith("v3/"):
            route, separator, query = path.partition("?")
            filter_ids = parse_qs(query, strict_parsing=True, max_num_fields=1) if separator else {}
            split_require(body is None and (
                (route == "v3/jobs" and set(filter_ids) == {"filter[workflow_id]"}
                 and len(filter_ids["filter[workflow_id]"]) == 1
                 and split_id(filter_ids["filter[workflow_id]"][0], SPLIT_UUID))
                or (not separator and route.startswith("v3/jobs/")
                    and split_id(route.removeprefix("v3/jobs/"), SPLIT_UUID))
            ), "Unexpected CircleCI execution read route.")
            route, auth = path, {"Authorization": f"Bearer {token}"}
        else:
            split_require(body is None, "Unexpected CircleCI v2 read body.")
            route, auth = f"v2/{path}", {"Circle-Token": token}
        request = Request(
            f"https://circleci.com/api/{route}", data=payload,
            headers={"Accept": "application/json", "Cache-Control": "no-cache", **auth},
            method=method,
        )
        try:
            with opener.open(request, timeout=20) as response:
                payload = response.read(4 * 1024 * 1024 + 1)
                if response.status != 200 or len(payload) > 4 * 1024 * 1024:
                    raise ValueError("Invalid response")
            data = json.loads(payload, object_pairs_hook=unique_json_object)
            if not isinstance(data, dict):
                raise ValueError("Invalid response")
            return data
        except (OSError, ValueError):
            raise ValueError("CircleCI read failed or returned malformed evidence.") from None

    return fetch


def circleci_pages(fetch, path, *, corroborated=False):
    items = []
    seen = set()
    token = None
    for _ in range(10):
        url = path if token is None else f"{path}?{urlencode({'page-token': token})}"
        page = fetch(url)
        split_require(
            isinstance(page, dict) and isinstance(page.get("items"), list)
            and all(isinstance(item, dict) for item in page["items"]) and not page.get("error"),
            "Incomplete CircleCI pagination.",
        )
        items.extend(page["items"])
        split_require(len(items) <= 100, "CircleCI graph exceeded its item bound.")
        if "next_page_token" not in page:
            split_require(corroborated and token is None, "Incomplete CircleCI pagination.")
            return items
        token = page["next_page_token"]
        if token is None:
            return items
        split_require(isinstance(token, str) and 0 < len(token) <= 4096 and token not in seen,
                      "Invalid or repeated CircleCI page token.")
        seen.add(token)
    raise ValueError("CircleCI evidence exceeded the pagination bound.")


def split_load_compiled(compiled):
    split_require(isinstance(compiled, str) and len(compiled.encode()) <= 64 * 1024,
                  "Missing or oversized compiled CircleCI configuration.")
    try:
        return json.loads(compiled, object_pairs_hook=unique_json_object)
    except json.JSONDecodeError:
        pass
    except RecursionError:
        raise ValueError("Malformed compiled CircleCI JSON.") from None
    try:
        import yaml
    except ImportError:
        raise ValueError("Split YAML verification requires PyYAML in the trusted controller interpreter.") from None

    class UniqueSafeLoader(yaml.SafeLoader):
        def construct_mapping(self, node, deep=False):
            mapping = {}
            for key_node, value_node in node.value:
                key = self.construct_object(key_node, deep=deep)
                split_require(isinstance(key, str) and key not in mapping, "Invalid or duplicate compiled YAML key.")
                mapping[key] = self.construct_object(value_node, deep=deep)
            return mapping
    try:
        split_require(not any(isinstance(token, (yaml.tokens.AnchorToken, yaml.tokens.AliasToken,
                                                 yaml.tokens.TagToken)) for token in yaml.scan(compiled)),
                      "Unexpected compiled YAML anchors, aliases or tags.")
        return yaml.load(compiled, Loader=UniqueSafeLoader)
    except (yaml.YAMLError, RecursionError):
        raise ValueError("Malformed compiled CircleCI YAML.") from None


def split_compiled_digest(compiled, pr, head, base, bindings, step_commands):
    graph = split_load_compiled(compiled)
    groups = {f"proof_{group}" for group in SPLIT_GROUPS}
    split_require(isinstance(graph, dict) and set(graph) == {"version", "jobs", "workflows"}
                  and type(graph["version"]) is int and graph["version"] == 2
                  and isinstance(graph["jobs"], dict) and set(graph["jobs"]) == groups
                  and graph["workflows"] == {"version": 2, SPLIT_WORKFLOW: {
                      "jobs": [f"proof_{group}" for group in SPLIT_GROUPS]}}
                  and type(graph["workflows"]["version"]) is int and bindings == len(groups),
                  "Unexpected compiled CircleCI workflow or job set.")
    normalized = {"PR": str(pr), "HEAD": head, "BASE": base}
    for group in SPLIT_GROUPS:
        job = graph["jobs"][f"proof_{group}"]
        environment = job.get("environment")
        split_require(isinstance(environment, list), "Unexpected compiled CircleCI environment representation.")
        env = {}
        for entry in environment:
            split_require(isinstance(entry, dict) and len(entry) == 1, "Unexpected compiled CircleCI environment entry.")
            key, value = next(iter(entry.items()))
            split_require(isinstance(key, str) and key not in env and isinstance(value, str),
                          "Duplicate or nonstring compiled CircleCI environment entry.")
            env[key] = value
        for key, value in normalized.items():
            split_require(env.get(f"PILOT_{key}") == value, f"Wrong compiled CircleCI {key} binding.")
            env[f"PILOT_{key}"] = f"__HADITHLY_{key}__"
        split_require(env.get("PILOT_MODE") == "split" and env.get("PILOT_GROUP") == group
                      and env.get("PILOT_ANDROID_SDK_LICENSES") == "owner-approved",
                      "Wrong compiled CircleCI split execution mode.")
        job["environment"] = env
        steps = job.get("steps")
        split_require(isinstance(steps, list) and len(steps) == 1 and isinstance(steps[0], dict)
                      and set(steps[0]) == {"run"} and isinstance(steps[0]["run"], dict),
                      "Unexpected compiled CircleCI run step.")
        step = steps[0]["run"]
        command = step.get("command")
        split_require(isinstance(command, str) and command, "Missing compiled CircleCI proof command.")
        command = command.encode()
        shell = b"#!/bin/bash --login -eo pipefail\n" if group == "ios" else b"#!/bin/bash -eo pipefail\n"
        split_require(hashlib.sha256(shell + command).hexdigest() == step_commands[group],
                      "Compiled proof command and approved execution wrapper differ.")
        step["command"] = {"bytes": len(command), "command_sha256": hashlib.sha256(command).hexdigest()}
    return hashlib.sha256(json.dumps(graph, sort_keys=True, separators=(",", ":"), ensure_ascii=True,
                                     allow_nan=False).encode()).hexdigest()


def split_time(value):
    try:
        parsed = datetime.fromisoformat(value)
        if parsed.tzinfo is not None:
            return parsed
    except (ValueError, TypeError):
        pass
    raise ValueError("Missing or invalid CircleCI execution timestamp.")


def verify_circleci_steps(response, pins, group, job_id, pipeline_id, workflow_id, start, stop):
    data = response.get("data") or {}
    attributes, references = data.get("attributes") or {}, data.get("references") or {}
    execution = attributes.get("parallel_executions")
    split_require(
        not response.get("error") and data.get("id") == job_id and attributes.get("name") == f"proof_{group}"
        and attributes.get("type") == "build" and attributes.get("phase") == "ended"
        and attributes.get("executor") == ("macos" if group == "ios" else "machine")
        and attributes.get("outcome") == "succeeded" and attributes.get("errors") in (None, [])
        and attributes.get("warnings") in (None, [])
        and all((references.get(key) or {}).get("id") == identifier for key, identifier in (
            ("pipeline", pipeline_id), ("workflow", workflow_id), ("project", SPLIT_PROJECT_ID),
        ))
        and split_time(attributes.get("started_at")) == start and split_time(attributes.get("ended_at")) == stop
        and isinstance(execution, list) and len(execution) == 1,
        "CircleCI execution is not one normal successful job for this exact group.",
    )
    split_require("index" not in execution[0] or (type(execution[0]["index"]) is int and execution[0]["index"] == 0),
                  "CircleCI reported a noninitial execution index.")
    steps = execution[0].get("steps")
    split_require(isinstance(steps, list) and len(steps) == 3, "Missing or unexpected CircleCI execution steps.")
    expected_name = f"Verify immutable helper and run stock {group} quality proof"
    for step, (expected, number) in zip(steps, (("Spin up environment", 0),
                                               ("Preparing environment variables", 99), (expected_name, 101)), strict=True):
        name, kind = step.get("name"), step.get("type")
        command = step.get("command")
        started, ended = split_time(step.get("started_at")), split_time(step.get("ended_at"))
        split_require(
            name == expected and isinstance(kind, str) and kind and type(step.get("num")) is int
            and step["num"] == number and not step.get("auto_rerun") and "ssh" not in kind.casefold()
            and step.get("is_insignificant") is False and step.get("phase") == "ended"
            and step.get("outcome") == "succeeded" and started <= ended <= stop,
            "Unexpected, interactive or unsuccessful CircleCI execution step.",
        )
        if number == 101:
            split_require(
                kind == "run" and type(step.get("exit_code")) is int and step["exit_code"] == 0
                and isinstance(command, str) and command
                and hashlib.sha256(command.encode()).hexdigest() == pins["step_command_sha256"][group]
                and start <= started < ended <= stop,
                "CircleCI did not execute the exact approved proof command successfully.",
            )
        else:
            split_require(kind not in {"run", "approval", "checkout"} and command in (None, "")
                          and step.get("exit_code") in (None, 0) and start - timedelta(minutes=5) <= started,
                          "Unexpected CircleCI platform initialization command.")


def split_reference(row, name):
    return (row.get("references", {}).get(name) or {}).get("id")


def split_search_rows(parent, key, count, *, statuses=False):
    node = parent.get(key)
    split_require(isinstance(node, dict) and type(node.get("total_count")) is int and node["total_count"] == count
                  and node.get("is_truncated") is False and isinstance(node.get("items"), list)
                  and len(node["items"]) == count and all(isinstance(item, dict) for item in node["items"]),
                  f"CircleCI nested {key} collection is not complete.")
    if statuses:
        for count_key, expected in (("count_by_phase", "ended"), ("count_by_outcome", "succeeded")):
            counts = node.get(count_key)
            split_require(isinstance(counts, dict) and counts.get(expected) == count
                          and all(type(value) is int and value >= 0 for value in counts.values())
                          and sum(counts.values()) == count, f"Unexpected CircleCI nested {key} counts.")
    return node["items"]


def verify_split_collections(fetch, pins, pipeline_id, number, created, workflow, jobs):
    workflow_id = workflow["id"]
    response = fetch("v3/jobs?" + urlencode({"filter[workflow_id]": workflow_id}))
    rows = response.get("data")
    page = response.get("page")
    split_require(isinstance(rows, list) and len(rows) == len(jobs) == 3 and not response.get("error")
                  and ("page" not in response or (isinstance(page, dict) and "next" in page
                                                  and page["next"] is None and page.get("prev") is None)),
                  "Incomplete CircleCI workflow-scoped jobs.")
    expected = {job["id"]: job for job in jobs}
    seen = set()
    for row in rows:
        attrs, job_id = row.get("attributes") or {}, row.get("id")
        split_require(job_id in expected and job_id not in seen
                      and all(split_reference(row, key) == value for key, value in (
                          ("project", SPLIT_PROJECT_ID), ("run", pipeline_id), ("workflow", workflow_id))),
                      "Wrong or duplicate CircleCI workflow-scoped job.")
        job = expected[job_id]
        split_require(attrs.get("name") == job["name"] and type(attrs.get("number")) is int
                      and attrs["number"] == job["job_number"] and attrs.get("type") == "build"
                      and attrs.get("phase") == "ended" and attrs.get("outcome") == "succeeded"
                      and split_time(attrs.get("started_at")) == split_time(job["started_at"])
                      and split_time(attrs.get("ended_at")) == split_time(job["stopped_at"]),
                      "CircleCI workflow-scoped job differs from its v2 receipt.")
        seen.add(job_id)
    split_require(seen == set(expected), "Incomplete CircleCI job identity set.")
    body = {
        "scope": {"project_ids": [SPLIT_PROJECT_ID], "from": (created - timedelta(minutes=1)).isoformat(),
                  "to": (created + timedelta(minutes=1)).isoformat()},
        "filter": f"pipeline.number == {number}", "order_by": "",
        "page": {"limit": 1, "cursor": ""}, "include": ["workflows.jobs", "workflows.pending_approvals"],
    }
    search = fetch("v3/runs/search", body)
    rows = search.get("data")
    split_require(isinstance(rows, list) and len(rows) == 1 and not search.get("error"),
                  "Missing or ambiguous exact CircleCI run search result.")
    run = rows[0]
    attrs = run.get("attributes") or {}
    split_require(run.get("id") == pipeline_id and split_reference(run, "project") == SPLIT_PROJECT_ID
                  and split_reference(run, "pipeline") == pins["definition"] and type(attrs.get("number")) is int
                  and attrs["number"] == number and attrs.get("phase") == "ended"
                  and attrs.get("current_outcome") == "succeeded" and attrs.get("errors") in (None, [])
                  and attrs.get("warnings") in (None, []) and split_time(attrs.get("created_at")) == created,
                  "CircleCI run search identity, state or timestamp mismatch.")
    nested, = split_search_rows(attrs, "workflows", 1, statuses=True)
    split_require(nested.get("id") == workflow_id and nested.get("name") == SPLIT_WORKFLOW
                  and nested.get("phase") == "ended" and nested.get("outcome") == "succeeded"
                  and nested.get("current_outcome") in (None, "succeeded") and nested.get("auto_rerun") is None
                  and not nested.get("tag") and split_time(nested.get("created_at")) == split_time(workflow["created_at"])
                  and split_time(nested.get("ended_at")) == split_time(workflow["stopped_at"]),
                  "CircleCI nested workflow differs from its v2 receipt.")
    seen.clear()
    for row in split_search_rows(nested, "jobs", 3, statuses=True):
        job_id = row.get("id")
        split_require(job_id in expected and job_id not in seen, "Wrong or duplicated nested CircleCI job.")
        job = expected[job_id]
        split_require(row.get("name") == job["name"] and type(row.get("number")) is int
                      and row["number"] == job["job_number"] and row.get("type") == "build"
                      and row.get("phase") == "ended" and row.get("outcome") == "succeeded"
                      and split_time(row.get("started_at")) == split_time(job["started_at"])
                      and split_time(row.get("ended_at")) == split_time(job["stopped_at"]),
                      "CircleCI nested job differs from its v2 receipt.")
        seen.add(job_id)
    split_require(seen == set(expected), "Incomplete CircleCI nested job identity set.")
    if "pending_approvals" in nested:
        split_search_rows(nested, "pending_approvals", 0)


def verify_circleci_split(pr, candidate, pipeline_id, fetch, now):
    try:
        return _verify_circleci_split(pr, candidate, pipeline_id, fetch, now)
    except (AttributeError, KeyError, TypeError):
        raise ValueError("Incomplete or malformed CircleCI evidence.") from None


def _verify_circleci_split(pr, candidate, pipeline_id, fetch, now):
    pins = split_pins()
    head, base = candidate
    split_require(
        type(pr) is int and pr > 0 and head != base and all(split_id(sha, SPLIT_SHA) for sha in candidate)
        and split_id(pipeline_id, SPLIT_UUID),
        "Select an exact PR, head, base and CircleCI pipeline UUID.",
    )
    repo_urls = {f"https://github.com/{REPO}", f"https://github.com/{REPO}.git"}
    definition = fetch(f"projects/{SPLIT_PROJECT_ID}/pipeline-definitions/{pins['definition']}")
    config_source = definition.get("config_source") or {}
    checkout_source = definition.get("checkout_source") or {}
    split_require(
        definition.get("id") == pins["definition"] and config_source.get("provider") == "github_oauth"
        and config_source.get("file_path") == SPLIT_CONFIG_PATH
        and (config_source.get("repo") or {}).get("full_name") == REPO
        and checkout_source.get("provider") == "github_oauth" and (checkout_source.get("repo") or {}).get("full_name") == REPO,
        "CircleCI pipeline definition is not the approved configuration source.",
    )
    pipeline_path = f"pipeline/{pipeline_id}"
    pipeline = fetch(pipeline_path)
    vcs = pipeline.get("vcs") or {}
    parameters = pipeline.get("trigger_parameters")
    expected_parameters = {
        "mode": "split", "run_pilot": True, "pr": str(pr), "head": head, "base": base,
        "android_sdk_licenses": "owner-approved",
    }
    if isinstance(parameters, dict) and parameters.get("run_pilot") == "true":
        parameters = {**parameters, "run_pilot": True}
    split_require(
        parameters is None or (isinstance(parameters, dict) and parameters.get("run_pilot") is True
                               and parameters == expected_parameters),
        "CircleCI pipeline parameters contradict the exact approved PR and base.",
    )
    number = pipeline.get("number")
    created = split_time(pipeline.get("created_at"))
    split_require(
        pipeline.get("id") == pipeline_id and pipeline.get("project_slug") == SPLIT_PROJECT_SLUG
        and pipeline.get("state") == "created" and pipeline.get("errors") == []
        and not pipeline.get("warnings") and type(number) is int and number > 0
        and (pipeline.get("trigger") or {}).get("type") == "api"
        and vcs.get("provider_name") == "GitHub" and vcs.get("target_repository_url") in repo_urls
        and vcs.get("origin_repository_url") in repo_urls and vcs.get("branch") == SPLIT_CONFIG_BRANCH
        and vcs.get("revision") == pins["revision"] and not vcs.get("tag")
        and now - timedelta(hours=24) <= created <= now + timedelta(minutes=2),
        "Wrong, failed or stale CircleCI pipeline.",
    )
    values = fetch(f"{pipeline_path}/values")
    expected_values = {
        "pipeline.id": pipeline_id, "pipeline.definition.id": pins["definition"],
        "pipeline.project.slug": SPLIT_PROJECT_SLUG, "pipeline.git.branch": SPLIT_CONFIG_BRANCH,
        "pipeline.git.revision": pins["revision"], "pipeline.trigger.type": "api",
    }
    split_require(all(values.get(key) == value for key, value in expected_values.items())
                  and values.get("pipeline.git.repo_url") in repo_urls, "CircleCI pipeline identity mismatch.")
    config = fetch(f"{pipeline_path}/config")
    source = config.get("source")
    split_require(
        isinstance(source, str) and hashlib.sha256(source.encode()).hexdigest() == pins["source_sha256"]
        and config.get("setup-config") in (None, "") and config.get("compiled-setup-config") in (None, "")
        and split_compiled_digest(config.get("compiled"), pr, head, base, pins["compiled_bindings"],
                                  pins["step_command_sha256"])
        == pins["compiled_sha256"],
        "CircleCI source or compiled configuration does not match the approved split graph.",
    )
    workflows = circleci_pages(fetch, f"{pipeline_path}/workflow", corroborated=True)
    split_require(len(workflows) == 1, "Missing, duplicate or unexpected CircleCI workflow.")
    workflow = workflows[0]
    workflow_id = workflow.get("id")
    workflow_start, workflow_stop = (split_time(workflow.get(key)) for key in ("created_at", "stopped_at"))
    split_require(
        split_id(workflow_id, SPLIT_UUID) and workflow.get("pipeline_id") == pipeline_id
        and workflow.get("pipeline_number") == number and workflow.get("project_slug") == SPLIT_PROJECT_SLUG
        and workflow.get("name") == SPLIT_WORKFLOW and workflow.get("status") == "success"
        and not workflow.get("tag") and not workflow.get("canceled_by") and not workflow.get("errored_by")
        and workflow.get("auto_rerun_number") in (None, 0)
        and created <= workflow_start < workflow_stop <= now + timedelta(minutes=2),
        "Wrong, failed or incomplete CircleCI workflow.",
    )
    jobs = circleci_pages(fetch, f"workflow/{workflow_id}/job", corroborated=True)
    groups = {f"proof_{group}": group for group in SPLIT_GROUPS}
    split_require(len(jobs) == len(groups), "Missing, duplicate or unexpected CircleCI build jobs.")
    receipts, job_ids, job_numbers = {}, set(), set()
    for job in jobs:
        group = groups.get(job.get("name"))
        job_id, job_number = job.get("id"), job.get("job_number")
        start, stop = (split_time(job.get(key)) for key in ("started_at", "stopped_at"))
        split_require(
            group is not None and group not in receipts and split_id(job_id, SPLIT_UUID)
            and job_id not in job_ids and type(job_number) is int and job_number > 0 and job_number not in job_numbers
            and job.get("project_slug") == SPLIT_PROJECT_SLUG and job.get("type") == "build"
            and job.get("status") == "success" and job.get("dependencies") == [] and not job.get("requires")
            and not any(job.get(key) for key in ("approved_by", "approval_request_id", "canceled_by"))
            and workflow_start <= start < stop <= workflow_stop,
            "Missing, duplicated, skipped or invalid CircleCI group job.",
        )
        details = fetch(f"jobs/{job_id}")
        split_require(
            all(details.get(key) == job.get(key) for key in ("name", "id", "job_number", "type", "status"))
            and details.get("project_id") == SPLIT_PROJECT_ID and details.get("pipeline_id") == pipeline_id
            and details.get("workflow_id") == workflow_id
            and not details.get("errors") and not details.get("warnings")
            and split_time(details.get("started_at")) == start and split_time(details.get("stopped_at")) == stop,
            "CircleCI job detail does not match its workflow receipt.",
        )
        verify_circleci_steps(fetch(f"v3/jobs/{job_id}"), pins, group, job_id, pipeline_id, workflow_id, start, stop)
        receipts[group] = job_number
        job_ids.add(job_id)
        job_numbers.add(job_number)
    verify_split_collections(fetch, pins, pipeline_id, number, created, workflow, jobs)
    return receipts


def split_github_get(path):
    return json.loads(run("gh", "api", "--method", "GET", f"repos/{REPO}/{path}", capture=True),
                      object_pairs_hook=unique_json_object)


def read_split_candidate(number):
    split_require(type(number) is int and number > 0, "Select an exact PR number.")
    pr = split_github_get(f"pulls/{number}")
    try:
        head_record, base_record = pr["head"], pr["base"]
        head, base, branch = head_record["sha"], base_record["sha"], head_record["ref"]
        split_require(
            pr["number"] == number and pr["state"] == "open" and base_record["ref"] == "main"
            and head_record["repo"]["full_name"] == REPO and base_record["repo"]["full_name"] == REPO
            and isinstance(branch, str) and branch and branch != "main" and head != base
            and all(split_id(sha, SPLIT_SHA) for sha in (head, base)),
            "Select an open same-repository Hadithly PR targeting main.",
        )
        for ref, sha in (("main", base), (branch, head)):
            current = split_github_get(f"git/ref/heads/{quote(ref, safe='')}")
            split_require(
                current["ref"] == f"refs/heads/{ref}" and current["object"]["type"] == "commit"
                and current["object"]["sha"] == sha,
                "The live GitHub branch or main has changed.",
            )
    except (KeyError, TypeError):
        raise ValueError("Incomplete GitHub candidate metadata.") from None
    split_require(
        clean_head() == base and not git("for-each-ref", "--format=%(refname)", "refs/replace"),
        "Run the split publisher from a clean, trusted checkout of exact current main.",
    )
    split_require(git("rev-parse", "--verify", f"{head}^{{commit}}") == head,
                  "Fetch the exact PR commit into the trusted repository without checking it out.")
    split_require(
        subprocess.run(["git", "--no-replace-objects", "merge-base", "--is-ancestor", base, head],
                       cwd=ROOT).returncode == 0,
        "Bring exact current main into the PR before requesting split proof.",
    )
    return head, base


def check_split_branch_policy():
    protection = split_github_get("branches/main/protection")
    required = protection.get("required_status_checks") if isinstance(protection, dict) else None
    split_require(
        isinstance(required, dict) and required.get("strict") is True
        and isinstance(required.get("contexts"), list) and STATUS in required["contexts"],
        "Main must require strict Hadithly local quality.",
    )


def check_split_unchanged_gate(base, head):
    split_require(
        subprocess.run(
            ["git", "--no-replace-objects", "diff", "--quiet", "--no-ext-diff", base, head, "--", *SPLIT_GATE_PATHS],
            cwd=ROOT,
        ).returncode == 0,
        "Split verification requires unchanged gate code and configuration; use the stock local gate.",
    )


def verify_split(args):
    token = os.environ.pop("HADITHLY_CIRCLECI_READ_TOKEN", None)
    split_pins()
    fetch = circleci_reader(token)
    split_require(split_id(args.split_pipeline, SPLIT_UUID), "Select a CircleCI pipeline UUID.")
    candidate = read_split_candidate(args.pr)
    head, base = candidate
    with check_lock(f"local-ci-{head}.lock", "Local quality is already running for this head."):
        split_require(check_scope(base, head) == "all", "Use stock local CI for narrower scopes.")
        check_commit_identity(base, head)
        run("git", "diff", "--check", "--no-ext-diff", base, head)
        check_document_links(base, head)
        check_backend_lock(base, head)
        check_split_unchanged_gate(base, head)
        check_split_branch_policy()
        receipts = verify_circleci_split(args.pr, candidate, args.split_pipeline, fetch, datetime.now(UTC))
        split_require(set(receipts) == set(SPLIT_GROUPS), "Every required split group must pass.")
        check_split_branch_policy()
        split_require(read_split_candidate(args.pr) == candidate, "The PR head or main changed during verification.")
        publish(head, "success", "Backend, shared, Android and iOS quality passed in verified split CI.")
        print(f"Reported {STATUS} for verified split jobs: {receipts}.")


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
    parser.add_argument("--split-pipeline", help="Verify an approved completed CircleCI split pipeline from exact main")
    cache = parser.add_mutually_exclusive_group()
    cache.add_argument(
        "--ios-derived-data", type=Path,
        default=argparse.SUPPRESS,
        help="Override the local CI cache for this Xcode build",
    )
    cache.add_argument(
        "--ios-worktree-cache", dest="ios_derived_data", action="store_const", const=None, default=argparse.SUPPRESS,
        help="Use Xcode's default per-project DerivedData location",
    )
    args = parser.parse_args()
    if args.split_pipeline is None:
        os.environ.pop("HADITHLY_CIRCLECI_READ_TOKEN", None)
    if args.split_pipeline is None and not hasattr(args, "ios_derived_data"):
        from quality import XCODE_BUILD

        args.ios_derived_data = Path.home() / "Library" / "Caches" / "Hadithly" / f"DerivedData-{XCODE_BUILD}"
    try:
        if args.split_pipeline is not None:
            if args.pr is None or args.full or args.ios_simulator or hasattr(args, "ios_derived_data"):
                parser.error("Use --split-pipeline with --pr only, from a trusted current-main checkout.")
            verify_split(args)
        elif args.check_squash_message is not None:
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

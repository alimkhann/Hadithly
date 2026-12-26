#!/usr/bin/env python3
"""Verify that local CI selects and reports the required scope."""

import argparse
import hashlib
import importlib.util
import json
import os
import shutil
import subprocess
import sys
import tempfile
import unittest
from copy import deepcopy
from datetime import UTC, datetime
from pathlib import Path
from unittest.mock import Mock, call, patch

import quality
from quality import GENERATED_FILES, GENERATED_WIRE_PATH

spec = importlib.util.spec_from_file_location("local_ci", Path(__file__).with_name("local-ci.py"))
runner = importlib.util.module_from_spec(spec)
spec.loader.exec_module(runner)


class NativeGateTests(unittest.TestCase):
    def test_blocking_style_findings_stop_before_native_builds(self):
        args = argparse.Namespace(ios_simulator="fixture", ios_derived_data=None)
        for path, lint, check, extra in (
            ("ios/Example.swift", "swift_findings", quality.ios_checks, [args]),
            ("android/Example.kt", "kotlin_findings", quality.android_checks, []),
        ):
            finding = quality.Finding(path, 4, "Indentation", "wrong indentation")
            with (
                self.subTest(path=path),
                tempfile.TemporaryDirectory() as directory,
                patch.object(quality, "ROOT", Path(directory)),
                patch("sys.stdout"),
                patch.object(quality, "output", return_value=f"Build version {quality.XCODE_BUILD}"),
                patch.object(quality, lint, return_value=[finding]),
                patch.object(quality, "checks", return_value=True) as builds,
            ):
                self.assertFalse(check([path], {path: [(4, 4)]}, *extra))
                builds.assert_not_called()
                self.assertTrue(check([path], {path: [(5, 5)]}, *extra))
                builds.assert_called_once()


class ScopeTests(unittest.TestCase):
    def test_publisher_startup_leaves_fresh_checkout_clean(self):
        with tempfile.TemporaryDirectory() as directory:
            for script in ("quality.py", "local-ci.py"):
                shutil.copyfile(Path(__file__).with_name(script), Path(directory) / script)
            subprocess.run([sys.executable, "-E", "local-ci.py", "--help"], cwd=directory, check=True, capture_output=True)
            self.assertEqual(sorted(os.listdir(directory)), ["local-ci.py", "quality.py"])

    def classify(self, *paths):
        raw = "".join(f":100644 100644 abcd123 abcd456 M\0{path}\0" for path in paths)
        with patch.object(runner, "run", return_value=raw) as git:
            scope = runner.check_scope("base", "head")
        git.assert_called_once_with("git", "diff", "--raw", "--no-renames", "-z", "base", "head", capture=True)
        return scope

    def test_docs_and_agent_instructions(self):
        self.assertEqual(self.classify("docs/README.md", "backend/README.md"), "docs")
        self.assertEqual(
            self.classify("AGENTS.md", "docs/agents/issue-tracker.md", ".agents/skills/native/SKILL.md"),
            "instructions",
        )

    def test_workflow_scope_is_narrow(self):
        self.assertEqual(self.classify("scripts/local-ci.py", "scripts/test_local_ci.py", "AGENTS.md"), "workflow")
        self.assertEqual(self.classify("scripts/quality.py"), "all")
        self.assertEqual(self.classify(".github/workflows/ci.yml"), "all")

    def test_coderabbit_config_is_only_targeted_when_regular(self):
        path = ".coderabbit.yaml"
        self.assertEqual(self.classify(path), "workflow")
        for diff, scope in (
            ("000000 100644 0000000 abcd123 A", "workflow"),
            ("100644 000000 abcd123 0000000 D", "all"),
            ("100644 100755 abcd123 abcd123 M", "all"),
            ("000000 120000 0000000 abcd123 A", "all"),
        ):
            with self.subTest(diff=diff), patch.object(runner, "run", return_value=f":{diff}\0{path}\0"):
                self.assertEqual(runner.check_scope("base", "head"), scope)

    def test_only_backend_tests_get_targeted_regressions(self):
        self.assertEqual(self.classify("backend/convex/readerVolumePage.test.ts"), "backend-tests")
        self.assertEqual(self.classify("backend/convex/evidenceCases.test.ts"), "all")
        self.assertEqual(self.classify("backend/convex/appAttest.test.ts"), "all")
        self.assertEqual(self.classify("backend/convex/offlineDumps.ts"), "all")

    def test_corpus_audit_scope_is_narrow(self):
        audit = "docs/evidence/HAD-57/audit.py"
        matrix = "docs/evidence/HAD-57/coverage.json"
        self.assertEqual(self.classify(audit, matrix, "scripts/local-ci.py"), "corpus-audit")
        self.assertEqual(self.classify(audit, "backend/convex/schema.ts"), "all")
        self.assertEqual(self.classify(audit, "docs/evidence/HAD-57/raw/archive.json"), "all")
        self.assertEqual(self.classify("docs/evidence/HAD-41/audit.py"), "all")

    def test_one_native_app_with_docs(self):
        self.assertEqual(self.classify("android/app/build.gradle.kts", "docs/README.md"), "android")
        self.assertEqual(self.classify("ios/Hadithly/Reader.swift"), "ios")
        self.assertEqual(self.classify("ios/HadithlyTests/Fixtures/README.md"), "ios")

    def test_plain_copy_is_only_fast_alone_or_with_docs(self):
        android = "android/app/src/main/res/values-ru/strings.xml"
        with patch.object(runner, "is_plain_copy_edit", return_value=True):
            self.assertEqual(self.classify(runner.IOS_COPY_CATALOG, android, "docs/README.md"), "copy")
            self.assertEqual(self.classify(android, "android/Saved.kt"), "android")
            self.assertEqual(self.classify(android, "ios/Saved.swift"), "all")
            self.assertEqual(self.classify(android, "scripts/local-ci.py"), "all")
        with patch.object(runner, "is_plain_copy_edit", return_value=False):
            self.assertEqual(self.classify(runner.IOS_COPY_CATALOG, android), "all")

    def test_copy_shape_and_runtime_values_are_not_relaxed(self):
        def catalog(key, value, state="translated"):
            return json.dumps({"strings": {key: {"localizations": {"ru": {
                "stringUnit": {"state": state, "value": value},
            }}}}})

        protected = catalog("la2.restore", "Восстановить покупку")
        self.assertFalse(runner.ios_plain_copy(protected, protected.replace("покупку", "доступ")))
        typed = json.loads(catalog("Appearance", "Тема"))
        typed["strings"]["Appearance"]["isCommentAutoGenerated"] = True
        previous = json.dumps(typed)
        typed["strings"]["Appearance"]["localizations"]["ru"]["stringUnit"]["value"] = "Оформление"
        self.assertTrue(runner.ios_plain_copy(previous, json.dumps(typed)))
        typed["strings"]["Appearance"]["isCommentAutoGenerated"] = 1
        self.assertFalse(runner.ios_plain_copy(previous, json.dumps(typed)))
        self.assertFalse(runner.ios_plain_copy(catalog("Section", "Раздел"), catalog("Section", "Глава")))

        old = catalog("Appearance", "Тема")
        self.assertTrue(runner.ios_plain_copy(old, catalog("Appearance", "Оформление")))
        for new in (
            catalog("New key", "Оформление"), catalog("Appearance", "%lld"), catalog("Appearance", ""),
            catalog("Appearance", "Оформление", "needs_review"), catalog("Appearance", "Оформление").replace(
                '"strings":', '"strings": {}, "strings":',
            ),
        ):
            with self.subTest(new=new), patch.object(runner, "run", side_effect=[old, new]):
                self.assertFalse(runner.is_plain_copy_edit("base", "head", runner.IOS_COPY_CATALOG))

        old = '<resources><string name="settings_appearance">Тема</string></resources>'
        revised = old.replace("Тема", "Оформление")
        self.assertTrue(runner.android_plain_copy(old, revised))
        def with_comment(xml):
            return xml.replace("<resources>", "<resources><!-- Existing note -->")

        self.assertTrue(runner.android_plain_copy(with_comment(old), with_comment(revised)))
        self.assertFalse(runner.android_plain_copy(old, with_comment(revised)))
        for new in (
            revised.replace('<string name=', '<string formatted="false" name='),
            revised.replace("Оформление", "@string/custom"),
            revised.replace("Оформление", "<b>Оформление</b>"),
            revised.replace("Оформление", "Тема %d"),
            revised.replace("Оформление", "Theme's options"),
            '<?xml version="1.0" encoding="us-ascii"?>' + revised,
            revised.replace("appearance", "other"),
        ):
            with self.subTest(new=new):
                self.assertFalse(runner.android_plain_copy(old, new))
        for key in ("q2_manage", "reader_volume_pill_suffix", "native_9041c6aa2c3d"):
            self.assertFalse(runner.android_plain_copy(
                old.replace("settings_appearance", key), revised.replace("settings_appearance", key),
            ))

    def test_full_for_shared_or_unfamiliar_changes(self):
        for paths in (
            ("ios/Hadithly/Reader.swift", "android/app/build.gradle.kts"),
            ("backend/convex/schema.ts",),
            ("scripts/local-ci.py", "android/app/build.gradle.kts"),
            ("ios/Hadithly/Core/Offline/OfflineStore.swift",),
            ("android/app/src/main/AndroidManifest.xml",),
            ("ios/Hadithly/App/AppEnvironment.swift",),
            ("android/app/src/main/kotlin/com/hadithly/app/core/data/ConvexRepository.kt",),
            ("android/app/src/main/kotlin/com/hadithly/app/HadithlyApplication.kt",),
            ("site/changelog.md",),
            ("docs/fixture.json",),
            (GENERATED_WIRE_PATH,),
            (next(iter(GENERATED_FILES)),),
        ):
            with self.subTest(paths=paths):
                self.assertEqual(self.classify(*paths), "all")

    def test_symlink_diff_needs_full_checks(self):
        raw = ":000000 120000 0000000 abcd123 A\0docs/link.md\0"
        with patch.object(runner, "run", return_value=raw):
            self.assertEqual(runner.check_scope("base", "head"), "all")

    def test_empty_diff_cannot_pass(self):
        with patch.object(runner, "run", return_value=""), self.assertRaises(ValueError):
            runner.check_scope("base", "head")


class DocumentLinkTests(unittest.TestCase):
    def setUp(self):
        directory = self.enterContext(tempfile.TemporaryDirectory())
        self.root = Path(directory).resolve()
        self.enterContext(patch.object(runner, "ROOT", self.root))
        self.git("init", "-q")
        self.git("config", "user.name", "Local CI test")
        self.git("config", "user.email", "ci@example.invalid")
        (self.root / ".gitignore").write_text("local-config.md\n")
        (self.root / "target.md").write_text("# Verified Heading\n")
        (self.root / "README.md").write_text("# Guide\n")
        self.base = self.commit()

    def git(self, *args):
        return runner.run("git", *args, capture=True).strip()

    def commit(self):
        self.git("add", ".")
        self.git("commit", "--quiet", "-m", "fixture")
        return self.git("rev-parse", "HEAD")

    def test_uses_the_committed_heading(self):
        (self.root / "README.md").write_text("[Heading](target.md#verified-heading)\n")
        head = self.commit()
        (self.root / "target.md").write_text("# Different On Disk\n")
        runner.check_document_links(self.base, head)

    def test_repeated_headings_support_same_file_and_cross_file_links(self):
        (self.root / "target.md").write_text("# Setup\n## SETUP\n### Setup\n")
        (self.root / "README.md").write_text(
            "# Setup\n## Setup\n\n"
            "[First setup](#setup)\n"
            "[Second setup](#setup-1)\n"
            "[Third setup elsewhere](target.md#setup-2)\n"
        )
        runner.check_document_links(self.base, self.commit())

    def test_numbered_headings_can_collide_with_generated_anchors(self):
        (self.root / "README.md").write_text(
            "# Setup\n# Setup-1\n# Setup\n"
            "# Install\n# Install\n# Install-1\n\n"
            "[Skip the reserved anchor](#setup-2)\n"
            "[Suffix the colliding numbered heading](#install-1-1)\n"
        )
        runner.check_document_links(self.base, self.commit())

    def test_missing_numbered_heading_fails(self):
        (self.root / "README.md").write_text("# Setup\n## Setup\n\n[Missing setup](#setup-2)\n")
        with self.assertRaisesRegex(ValueError, r"missing Markdown heading #setup-2\."):
            runner.check_document_links(self.base, self.commit())

    def test_fenced_examples_do_not_consume_heading_numbers(self):
        for marker in ("`", "~"):
            with self.subTest(marker=marker):
                fence = marker * 4
                (self.root / "target.md").write_text(
                    f"# Setup\n{fence}md\n# Setup\n{marker * 3}\n"
                    f"# Setup\n{fence}\n## Setup\n"
                )
                (self.root / "README.md").write_text("[Second](target.md#setup-1)\n")
                runner.check_document_links(self.base, self.commit())
                (self.root / "README.md").write_text("[Missing](target.md#setup-2)\n")
                with self.assertRaisesRegex(ValueError, "missing Markdown heading"):
                    runner.check_document_links(self.base, self.commit())

    def test_batch_checks_nested_paths_and_reads_each_heading_target_once(self):
        nested = self.root / "more docs"
        nested.mkdir()
        (nested / "ملف.md").write_text("[Root](../) [Target](../target.md#verified-heading)\n")
        (self.root / "README.md").write_text(
            "[Folder](more%20docs/) [Page](more%20docs/ملف.md) [Again](target.md#verified-heading)\n"
        )
        head = self.commit()
        with patch.object(runner.subprocess, "run", wraps=subprocess.run) as run:
            runner.check_document_links(self.base, head)
        self.assertEqual([cmd.args[0][1] for cmd in run.call_args_list], ["diff", "cat-file", "show"])

    def test_batch_handles_newlines_and_reports_correct_source(self):
        (self.root / "two\nlines.md").write_text("# Two\n")
        (self.root / "README.md").write_text("[Two](two%0Alines.md#two)\n")
        runner.check_document_links(self.base, self.commit())
        (self.root / "target.md").write_text("[Bad](absent.md)\n")
        with self.assertRaisesRegex(ValueError, "target.md links to missing repository path absent.md"):
            runner.check_document_links(self.base, self.commit())

    def test_link_cannot_inject_batch_query(self):
        (self.root / "README.md").write_text("[Bad](target.md%00README.md)\n")
        with self.assertRaisesRegex(ValueError, "invalid repository path"):
            runner.check_document_links(self.base, self.commit())

    def test_ignored_local_link_fails(self):
        (self.root / "local-config.md").write_text("# Local only\n")
        (self.root / "README.md").write_text("[Config](local-config.md)\n")
        with self.assertRaisesRegex(ValueError, "missing repository path"):
            runner.check_document_links(self.base, self.commit())


class BackendLockTests(unittest.TestCase):
    def check(self, package, *, version=3):
        lock = {"lockfileVersion": version, "packages": {"": {}, "node_modules/example": package}}
        with patch.object(runner, "run", side_effect=["backend/package-lock.json\0", json.dumps(lock)]) as git:
            runner.check_backend_lock("base", "head")
        git.assert_called_with("git", "show", "head:backend/package-lock.json", capture=True)

    def test_unchanged_lock_needs_no_read(self):
        with patch.object(runner, "run", return_value="") as git:
            runner.check_backend_lock("base", "head")
        git.assert_called_once_with(
            "git", "diff", "--name-only", "-z", "base", "head", "--", "backend/package-lock.json", capture=True
        )

    def test_verified_registry_entry(self):
        self.check({
            "resolved": "https://registry.npmjs.org/@scope/example/-/example-1.0.0.tgz",
            "integrity": f"sha512-{'A' * 86}==",
        })

    def test_foreign_or_unverified_dependencies_fail(self):
        origin = "https://registry.npmjs.org/example/-/example-1.0.0.tgz"
        integrity = f"sha512-{'A' * 86}=="
        for url in ("http://registry.npmjs.org/example.tgz", "https://registry.npmjs.org.evil.test/example.tgz",
                    "https://registry.npmjs.org@evil.test/example.tgz", "file:../example", "git+https://example.test/example"):
            with self.subTest(url=url), self.assertRaisesRegex(ValueError, "must resolve"):
                self.check({"resolved": url, "integrity": integrity})
        for value in ("", "sha256-AAAA", f"sha512-{'A' * 85}B=="):
            with self.subTest(integrity=value), self.assertRaisesRegex(ValueError, "must resolve"):
                self.check({"resolved": origin, "integrity": value})
        with self.assertRaisesRegex(ValueError, "npm v3 lockfile"):
            self.check({"resolved": origin, "integrity": integrity}, version=2)


class DestinationTests(unittest.TestCase):
    def test_available_ios_device(self):
        version = f"Xcode 27.2\nBuild version {quality.XCODE_BUILD}\n"
        devices = {"devices": {"com.apple.CoreSimulator.SimRuntime.iOS-27-0": [{"udid": "ABC"}]}}
        with patch.object(runner, "run", side_effect=[version, json.dumps(devices)]):
            runner.check_ios_destination("abc", {})

    def test_reject_wrong_build_and_unavailable_or_non_ios_device(self):
        version = f"Build version {quality.XCODE_BUILD}"
        devices = {"devices": {"com.apple.CoreSimulator.SimRuntime.watchOS-27-0": [{"udid": "ABC"}]}}
        for replies in [["Build version old"], [version, json.dumps(devices)], [version, '{"devices": {}}']]:
            with patch.object(runner, "run", side_effect=replies), self.assertRaises(ValueError):
                runner.check_ios_destination("ABC", {})


class NativeQualityTests(unittest.TestCase):
    def setUp(self):
        self.destination = self.enterContext(patch.object(runner, "check_ios_destination"))
        self.args = argparse.Namespace(pr=3, ios_simulator="sim", ios_derived_data=None)
        self.enterContext(patch.object(runner, "configure_fixtures"))
        home = self.enterContext(tempfile.TemporaryDirectory())
        self.enterContext(patch.object(runner.Path, "home", return_value=Path(home)))
        self.run = self.enterContext(patch.object(runner, "run", return_value="javac 21.0.1"))
        self.read = self.enterContext(patch.object(runner, "read_candidate", return_value=("head", "base")))
        self.enterContext(patch.dict(os.environ, JAVA_HOME="/tools/jdk"))
        self.enterContext(patch("sys.platform", "linux"))

    def groups(self):
        return [cmd.args[4] for cmd in self.run.call_args_list if cmd.args[0] == "uv"]

    def test_android_uses_linux_jdk_and_runs_privacy_guard(self):
        with patch.dict(os.environ, LANG="en_US.UTF-8", LC_ALL="C.UTF-8"):
            runner.run_quality("android", ("head", "base"), self.args)
        self.destination.assert_not_called()
        self.assertEqual(self.groups(), ["android"])
        env = self.run.call_args.kwargs["env"]
        self.assertEqual(env["JAVA_HOME"], "/tools/jdk")
        self.assertEqual(env.get("LC_ALL"), "C.UTF-8")
        self.assertTrue(any("convex/evidenceCases.test.ts" in cmd.args for cmd in self.run.call_args_list))

    def test_invalid_destination_stops_before_install_and_builds(self):
        self.destination.side_effect = ValueError("unavailable")
        for scope in ("ios", "all"):
            with self.assertRaisesRegex(ValueError, "unavailable"):
                runner.run_quality(scope, ("head", "base"), self.args)
        self.run.assert_not_called()

    def test_wrong_linux_jdk_stops_before_install(self):
        self.run.return_value = "javac 22"
        with self.assertRaisesRegex(ValueError, "JDK 21"):
            runner.run_quality("android", ("head", "base"), self.args)
        self.assertFalse(any(cmd.args[0] == "npm" for cmd in self.run.call_args_list))

    def test_shared_suite_leaves_room_for_concurrent_typecheck(self):
        for cpus, workers in [(None, "1"), (1, "1"), (4, "3"), (12, "4")]:
            self.run.reset_mock()
            with patch.object(os, "cpu_count", return_value=cpus):
                runner.run_quality("all", ("head", "base"), self.args)
            for cmd in self.run.call_args_list:
                if cmd.args[0] == "uv":
                    expected = workers if cmd.args[4] == "shared" else None
                    self.assertEqual(cmd.kwargs["env"].get("VITEST_MAX_WORKERS"), expected)

    def test_full_runs_each_group_on_the_same_base(self):
        runner.run_quality("all", ("head", "base"), self.args)
        self.assertEqual(self.groups(), ["shared", "android", "ios"])
        for cmd in self.run.call_args_list:
            if cmd.args[0] == "uv":
                self.assertEqual(cmd.args[5:7], ("--base", "base"))

    def test_mac_full_run_routes_simulator_and_cache_only_to_ios(self):
        self.args.ios_derived_data = Path("DerivedData")
        with patch("sys.platform", "darwin"):
            runner.run_quality("all", ("head", "base"), self.args)
        self.run.assert_any_call("/usr/libexec/java_home", "-v", "21", capture=True)
        builds = [cmd.args for cmd in self.run.call_args_list if cmd.args[0] == "uv"]
        self.assertEqual([cmd[7:] for cmd in builds], [
            (), (), ("--ios-simulator", "sim", "--ios-derived-data", str(self.args.ios_derived_data.resolve())),
        ])

    def test_stale_candidate_stops_before_next_build(self):
        current = ("head", "base")
        for responses, expected in [
            ([("other", "base")], ["shared"]),
            ([current, ("head", "new-base")], ["shared", "android"]),
        ]:
            with self.subTest(responses=responses):
                self.run.reset_mock()
                self.read.side_effect = responses
                with self.assertRaisesRegex(ValueError, "changed"):
                    runner.run_quality("all", ("head", "base"), self.args)
                self.assertEqual(self.groups(), expected)


class CommitIdentityTests(unittest.TestCase):
    def test_real_git_checks_raw_author_and_committer_even_with_mailmap(self):
        root = Path(self.enterContext(tempfile.TemporaryDirectory())).resolve()
        self.enterContext(patch.object(runner, "ROOT", root))
        git_env = {name: value for name, value in os.environ.items() if not name.startswith("GIT_")}
        git_env.update(GIT_CONFIG_GLOBAL=os.devnull, GIT_CONFIG_NOSYSTEM="1")
        self.enterContext(patch.dict(os.environ, git_env, clear=True))
        runner.git("init", "--quiet", "--template=")

        owner = "74613123+alimkhann@users.noreply.github.com"
        github = "noreply@github.com"
        alias = "74613123+alimkhann-review@users.noreply.github.com"
        mailmap = {alias: owner, owner: alias, github: alias}
        (root / ".mailmap").write_text(
            "".join(f"<{mapped}> <{raw}>\n" for raw, mapped in mailmap.items()), encoding="utf-8",
        )
        runner.git("add", ".mailmap")

        def commit(author, committer):
            runner.run("git", "commit", "--quiet", "--allow-empty", "-m", "Fixture commit", env={
                **git_env,
                "GIT_AUTHOR_NAME": "Fixture author",
                "GIT_AUTHOR_EMAIL": author,
                "GIT_COMMITTER_NAME": "Fixture committer",
                "GIT_COMMITTER_EMAIL": committer,
            })
            return runner.git("rev-parse", "HEAD")

        base = commit(owner, owner)
        tree = runner.git("rev-parse", f"{base}^{{tree}}")
        for author, committer, allowed in (
            (owner, owner, True),
            (owner, github, True),
            (alias, github, False),
            (owner, alias, False),
        ):
            head = commit(author, committer)
            with self.subTest(author=author, committer=committer):
                self.assertEqual(
                    runner.git("show", "-s", "--format=%aE%n%cE", head).splitlines(),
                    [mailmap[author], mailmap[committer]],
                )
                for check, args in (
                    (runner.check_commit_identity, (base, head)),
                    (runner.verify_squash_identity, (head, tree)),
                ):
                    with self.subTest(check=check.__name__):
                        if allowed:
                            check(*args)
                        else:
                            with self.assertRaisesRegex(ValueError, f"{head}: use the repository-approved"):
                                check(*args)
            base = head

    def test_only_approved_raw_identities_and_no_coauthors(self):
        owner = runner.OWNER_COMMIT_EMAIL
        for author, committer, body, allowed in (
            (owner, owner, "Clean body", True),
            (owner, "noreply@github.com", "Clean squash", True),
            ("dot@users.noreply.github.com", owner, "Clean body", False),
            (owner, "user@example.test", "Clean body", False),
            (owner, owner, "Clean body\n\n Co-AUTHORED-BY : agent <user@example.test>\r\n", False),
        ):
            with self.subTest(author=author, committer=committer, body=body):
                record = "\0".join(("earlier", owner, owner, "Clean", "candidate", author, committer, body, ""))
                with patch.object(runner, "run", return_value=record) as run:
                    if allowed:
                        runner.check_commit_identity("base", "head")
                    else:
                        with self.assertRaisesRegex(ValueError, "candidate"):
                            runner.check_commit_identity("base", "head")
                    self.assertIn("base..head", run.call_args.args)
                    self.assertNotIn("--first-parent", run.call_args.args)

    def test_rejects_malformed_output(self):
        with patch.object(runner, "run", return_value="truncated"):
            with self.assertRaisesRegex(ValueError, "Malformed"):
                runner.check_commit_identity("base", "head")

    def test_clean_topic_does_not_validate_later_squash_message(self):
        owner = runner.OWNER_COMMIT_EMAIL
        sha, tree = "a" * 40, "b" * 40

        def record(message, committer="noreply@github.com"):
            return "\0".join((sha, owner, committer, message, ""))

        with patch.object(runner, "run", return_value=record("Clean topic")):
            runner.check_commit_identity("base", "head")
        runner.check_squash_message("Explicit title\n\nReviewed body")
        unapproved = "Explicit title\n\nReviewed body\nCo-authored-by: Dot <dot@users.noreply.github.com>"
        with self.assertRaisesRegex(ValueError, "omit Co-authored-by"):
            runner.check_squash_message(unapproved)
        with patch.object(runner, "run", return_value=record(unapproved)):
            with self.assertRaisesRegex(ValueError, "omit Co-authored-by"):
                runner.verify_squash_identity(sha, tree)
        with patch.object(runner, "run", side_effect=[record("Clean final"), tree]):
            runner.verify_squash_identity(sha, tree)
        with patch.object(runner, "run", side_effect=[record("Clean final"), "c" * 40]):
            with self.assertRaisesRegex(ValueError, "merged tree"):
                runner.verify_squash_identity(sha, tree)
        with patch.object(runner, "run", return_value=record("Clean final", "other@example.test")):
            with self.assertRaisesRegex(ValueError, "repository-approved"):
                runner.verify_squash_identity(sha, tree)


class SquashMessagePreflightTests(unittest.TestCase):
    def test_requires_a_title_and_a_blank_line_before_any_body(self):
        directory = self.enterContext(tempfile.TemporaryDirectory())
        message_file = Path(directory) / "squash-message.txt"
        script = Path(__file__).with_name("local-ci.py").resolve()
        for message, error in (
            (" \t\n\n", "include a non-blank title"),
            ("\n\nReviewed body\n", "include a non-blank title"),
            ("Guard commit attribution (#170)\nReviewed body\n", "blank line between the title and body"),
            ("Guard commit attribution (#170)", None),
            ("Guard commit attribution (#170)\n", None),
            ("Reviewed title\n\nReviewed body\n", None),
            ("Reviewed title\r\n \t\r\n\r\nReviewed body\r\n", None),
            ("Reviewed title\n\nCo-authored-by: Test <test@example.test>\n", "omit Co-authored-by"),
        ):
            with self.subTest(message=message):
                message_file.write_bytes(message.encode("utf-8"))
                result = subprocess.run(
                    [sys.executable, "-B", script, "--check-squash-message", message_file],
                    capture_output=True, text=True, check=False,
                )
                if error is None:
                    self.assertEqual(result.returncode, 0, result.stderr)
                else:
                    self.assertEqual(result.returncode, 1, result.stdout)
                    self.assertIn(error, result.stderr)


class StatusTests(unittest.TestCase):
    def setUp(self):
        home = self.enterContext(tempfile.TemporaryDirectory())
        self.enterContext(patch.object(runner.Path, "home", return_value=Path(home)))
        self.args = argparse.Namespace(pr=3, full=False)
        self.read = Mock(return_value=("head", "base"))
        self.commands = Mock()
        self.status = Mock()
        self.quality = Mock()
        self.workflow = Mock()
        self.corpus_audit = Mock()
        self.scope = Mock(return_value="docs")
        self.identity = Mock()
        for name, mock in (
            ("read_candidate", self.read), ("run", self.commands), ("publish", self.status),
            ("run_quality", self.quality), ("check_scope", self.scope),
            ("check_commit_identity", self.identity),
            ("check_document_links", Mock()), ("check_backend_lock", Mock()),
            ("run_workflow_checks", self.workflow),
            ("run_corpus_audit_checks", self.corpus_audit),
        ):
            patcher = patch.object(runner, name, mock)
            patcher.start()
            self.addCleanup(patcher.stop)

    def test_docs_runs_without_native_tools_and_reports_actual_checks(self):
        runner.verify(self.args)
        self.commands.assert_called_once_with("git", "diff", "--check", "base", "head")
        self.quality.assert_not_called()
        self.assertEqual(self.status.call_args_list, [
            call("head", "pending", "Local verification running for docs scope."),
            call("head", "success", runner.CHECKS["docs"]),
        ])

    def test_copy_runs_localization_only_unless_full_is_requested(self):
        self.scope.return_value = "copy"
        runner.verify(self.args)
        self.quality.assert_not_called()
        self.assertEqual(self.commands.call_args_list[-1].args, (
            "python3", "-B", "scripts/localization_audit.py", "--allow-drafts",
        ))
        self.assertEqual(self.status.call_args.args, ("head", "success", runner.CHECKS["copy"]))

        self.args.full = True
        runner.verify(self.args)
        self.quality.assert_called_once_with("all", ("head", "base"), self.args)

    def test_workflow_runs_targeted_checks_without_apps(self):
        self.scope.return_value = "workflow"
        runner.verify(self.args)
        self.workflow.assert_called_once_with()
        self.quality.assert_not_called()
        self.assertEqual(self.status.call_args.args, ("head", "success", runner.CHECKS["workflow"]))

    def test_status_descriptions_fit_github(self):
        self.assertTrue(all(len(message) <= 140 for message in runner.CHECKS.values()))

    def test_corpus_audit_reports_fixtures_and_matrix_without_native_tools(self):
        self.scope.return_value = "corpus-audit"
        runner.verify(self.args)
        self.corpus_audit.assert_called_once_with()
        self.quality.assert_not_called()
        self.assertEqual(self.status.call_args.args, ("head", "success", runner.CHECKS["corpus-audit"]))

    def test_docs_with_bad_commit_identity_fails_before_checks(self):
        self.identity.side_effect = ValueError("Bad identity")
        with self.assertRaisesRegex(ValueError, "Bad identity"):
            runner.verify(self.args)
        self.identity.assert_called_once_with("base", "head")
        self.commands.assert_not_called()
        self.assertEqual(self.status.call_args.args[:2], ("head", "failure"))

    def test_moved_base_fails(self):
        self.read.side_effect = [("head", "base"), ("head", "new-base")]
        with self.assertRaises(ValueError):
            runner.verify(self.args)
        self.assertEqual(self.status.call_args.args[:2], ("head", "failure"))

    def test_failed_check_never_publishes_success(self):
        self.commands.side_effect = subprocess.CalledProcessError(1, "git diff --check")
        with self.assertRaises(subprocess.CalledProcessError):
            runner.verify(self.args)
        self.assertEqual(self.status.call_args.args[:2], ("head", "failure"))

    def test_duplicate_run_cannot_overwrite_the_status(self):
        with runner.check_lock("local-ci-head.lock", "busy"):
            with self.assertRaisesRegex(ValueError, "already running"):
                runner.verify(self.args)
        self.status.assert_not_called()

    def test_full_flag_can_only_increase_scope(self):
        self.args.full = True
        runner.verify(self.args)
        self.quality.assert_called_once_with("all", ("head", "base"), self.args)


class CircleSplitReceiptTests(unittest.TestCase):
    pr = 302
    head, base, revision = "a" * 40, "b" * 40, "c" * 40
    pipeline = "11111111-1111-4111-8111-111111111111"
    workflow = "22222222-2222-4222-8222-222222222222"
    definition = "77777777-7777-4777-8777-777777777777"
    now = datetime(2026, 12, 26, 20, 30, tzinfo=UTC)
    source = "version: 2.1\n# approved split fixture\n"

    def setUp(self):
        self.pipeline_path = f"pipeline/{self.pipeline}"
        self.jobs_path = f"workflow/{self.workflow}/job"
        self.definition_path = f"projects/{runner.SPLIT_PROJECT_ID}/pipeline-definitions/{self.definition}"
        self.compiled_graph = {
            "version": 2, "workflows": {"version": 2, runner.SPLIT_WORKFLOW: {
                "jobs": [f"proof_{group}" for group in runner.SPLIT_GROUPS]}}, "jobs": {},
        }
        normalized = deepcopy(self.compiled_graph)
        command_digests = {}
        for group in runner.SPLIT_GROUPS:
            env = {"PILOT_MODE": "split", "PILOT_GROUP": group, "PILOT_PR": str(self.pr),
                   "PILOT_HEAD": self.head, "PILOT_BASE": self.base, "PILOT_ANDROID_SDK_LICENSES": "owner-approved"}
            command = f"bash verified-helper {group}\n"
            preamble = "#!/bin/bash --login -eo pipefail\n" if group == "ios" else "#!/bin/bash -eo pipefail\n"
            command_digests[group] = hashlib.sha256((preamble + command).encode()).hexdigest()
            job = {"resource_class": "small", "environment": [{key: value} for key, value in env.items()],
                   "steps": [{"run": {"name": f"Verify immutable helper and run stock {group} quality proof",
                                      "command": command, "no_output_timeout": "30m"}}]}
            self.compiled_graph["jobs"][f"proof_{group}"] = job
            normalized_job = deepcopy(job)
            normalized_job["environment"] = {**env, "PILOT_PR": "__HADITHLY_PR__",
                                             "PILOT_HEAD": "__HADITHLY_HEAD__", "PILOT_BASE": "__HADITHLY_BASE__"}
            normalized_job["steps"][0]["run"]["command"] = {
                "bytes": len(command.encode()), "command_sha256": hashlib.sha256(command.encode()).hexdigest()}
            normalized["jobs"][f"proof_{group}"] = normalized_job
        self.compiled = json.dumps(self.compiled_graph)
        pins = {
            "definition": self.definition, "revision": self.revision,
            "source_sha256": "15383a5e324d61531541624a785cc7072be2f9f877f829fe9ed5102abbfdae85",
            "compiled_sha256": hashlib.sha256(json.dumps(normalized, sort_keys=True, separators=(",", ":"),
                                                         ensure_ascii=True).encode()).hexdigest(),
            "compiled_bindings": 3, "step_command_sha256": command_digests,
        }
        self.enterContext(patch.object(runner, "SPLIT_APPROVED_CONFIG", pins))
        project = runner.SPLIT_PROJECT_SLUG
        repo_url = f"https://github.com/{runner.REPO}"
        self.responses = {
            self.definition_path: {
                "id": self.definition, "config_source": {
                    "provider": "github_oauth", "repo": {"full_name": runner.REPO},
                    "file_path": ".circleci/config.yml",
                },
                "checkout_source": {"provider": "github_oauth", "repo": {"full_name": runner.REPO}},
            },
            self.pipeline_path: {
                "id": self.pipeline, "number": 17, "project_slug": project, "state": "created", "errors": [],
                "created_at": "2026-12-26T20:00:00Z", "trigger": {"type": "api"},
                "trigger_parameters": {
                    "mode": "split", "run_pilot": True, "pr": str(self.pr), "head": self.head,
                    "base": self.base, "android_sdk_licenses": "owner-approved",
                },
                "vcs": {
                    "provider_name": "GitHub", "target_repository_url": repo_url,
                    "origin_repository_url": repo_url, "branch": runner.SPLIT_CONFIG_BRANCH,
                    "revision": self.revision,
                },
            },
            f"{self.pipeline_path}/values": {
                "pipeline.id": self.pipeline, "pipeline.definition.id": self.definition,
                "pipeline.project.slug": project, "pipeline.git.repo_url": repo_url,
                "pipeline.git.branch": runner.SPLIT_CONFIG_BRANCH, "pipeline.git.revision": self.revision,
                "pipeline.trigger.type": "api",
            },
            f"{self.pipeline_path}/config": {
                "source": self.source, "compiled": self.compiled,
                "setup-config": "", "compiled-setup-config": "",
            },
            f"{self.pipeline_path}/workflow": {
                "items": [{
                    "id": self.workflow, "pipeline_id": self.pipeline, "pipeline_number": 17,
                    "name": "hadithly_split_proof", "project_slug": project, "status": "success",
                    "created_at": "2026-12-26T20:01:00Z", "stopped_at": "2026-12-26T20:20:00Z",
                }], "next_page_token": None,
            },
            self.jobs_path: {"items": [], "next_page_token": None},
        }
        for index, group in enumerate(("shared", "android", "ios"), 3):
            digit = str(index)
            job_id = f"{digit * 8}-{digit * 4}-4{digit * 3}-8{digit * 3}-{digit * 12}"
            job = {
                "name": f"proof_{group}", "id": job_id, "job_number": index + 98, "status": "success",
                "type": "build", "started_at": "2026-12-26T20:02:00Z", "stopped_at": "2026-12-26T20:19:00Z",
            }
            self.responses[self.jobs_path]["items"].append({
                **job, "project_slug": project, "dependencies": [], "requires": {},
            })
            self.responses[f"jobs/{job_id}"] = {
                **job, "project_id": runner.SPLIT_PROJECT_ID,
                "pipeline_id": self.pipeline, "workflow_id": self.workflow,
            }
            self.responses[f"v3/jobs/{job_id}"] = {"data": {
                "id": job_id, "references": {
                    "project": {"id": runner.SPLIT_PROJECT_ID}, "pipeline": {"id": self.pipeline},
                    "workflow": {"id": self.workflow},
                }, "attributes": {
                    "name": job["name"], "type": "build", "phase": "ended", "outcome": "succeeded",
                    "executor": "macos" if group == "ios" else "machine", "started_at": job["started_at"], "ended_at": job["stopped_at"], "errors": [], "warnings": [],
                    "parallel_executions": [{"steps": [
                        {"num": 0, "name": "Spin up environment", "type": "setup", "is_insignificant": False,
                         "phase": "ended", "outcome": "succeeded", "started_at": "2026-12-26T20:01:58Z",
                         "ended_at": "2026-12-26T20:01:59Z"},
                        {"num": 99, "name": "Preparing environment variables", "type": "environment",
                         "is_insignificant": False, "phase": "ended", "outcome": "succeeded",
                         "started_at": "2026-12-26T20:02:00Z", "ended_at": "2026-12-26T20:02:01Z"},
                        {"num": 101, "name": f"Verify immutable helper and run stock {group} quality proof",
                         "type": "run", "is_insignificant": False, "phase": "ended", "outcome": "succeeded",
                         "command": ("#!/bin/bash --login -eo pipefail\n" if group == "ios" else
                                     "#!/bin/bash -eo pipefail\n") + f"bash verified-helper {group}\n", "exit_code": 0,
                         "started_at": "2026-12-26T20:03:00Z", "ended_at": "2026-12-26T20:18:00Z"},
                    ]}],
                },
            }}
        def group(rows):
            return {"items": rows, "total_count": len(rows), "is_truncated": False,
                    "count_by_phase": {"ended": len(rows)}, "count_by_outcome": {"succeeded": len(rows)}}

        rows = [{"id": job["id"], "name": job["name"], "number": job["job_number"], "type": "build",
                 "phase": "ended", "outcome": "succeeded", "started_at": job["started_at"],
                 "ended_at": job["stopped_at"]} for job in self.responses[self.jobs_path]["items"]]
        self.v3_jobs_path = "v3/jobs?filter%5Bworkflow_id%5D=" + self.workflow
        self.responses[self.v3_jobs_path] = {"data": [
            {"id": item["id"], "attributes": {key: value for key, value in item.items() if key != "id"},
             "references": {"project": {"id": runner.SPLIT_PROJECT_ID}, "run": {"id": self.pipeline},
                            "workflow": {"id": self.workflow}}} for item in rows]}
        self.search_path = "v3/runs/search"
        self.responses[self.search_path] = {"data": [{
            "id": self.pipeline, "references": {"project": {"id": runner.SPLIT_PROJECT_ID},
                                                "pipeline": {"id": self.definition}},
            "attributes": {"number": 17, "phase": "ended", "current_outcome": "succeeded",
                           "created_at": "2026-12-26T20:00:00Z", "workflows": group([{
                               "id": self.workflow, "name": runner.SPLIT_WORKFLOW, "phase": "ended",
                               "outcome": "succeeded", "created_at": "2026-12-26T20:01:00Z",
                               "ended_at": "2026-12-26T20:20:00Z", "jobs": group(rows),
                           }])},
        }]}
        self.fetch = Mock(side_effect=lambda path, body=None: deepcopy(self.responses[path]))

    def receipt(self):
        return runner.verify_circleci_split(self.pr, (self.head, self.base), self.pipeline, self.fetch, self.now)

    def test_exact_completed_graph_returns_three_real_group_receipts(self):
        self.assertEqual(self.receipt(), {"shared": 101, "android": 102, "ios": 103})

    def test_retained_inactive_definitions_are_not_the_approved_compiled_graph(self):
        altered = deepcopy(self.compiled_graph)
        altered["jobs"]["proof"] = deepcopy(altered["jobs"]["proof_shared"])
        self.responses[f"{self.pipeline_path}/config"]["compiled"] = json.dumps(altered)
        with self.assertRaises(ValueError):
            self.receipt()

    def test_compiled_duplicate_environment_and_changed_command_never_pass(self):
        for edit in (
            lambda graph: graph["jobs"]["proof_shared"]["environment"].append({"PILOT_HEAD": self.head}),
            lambda graph: graph["jobs"]["proof_shared"]["environment"].append({"SECRET": "extra"}),
            lambda graph: graph["jobs"]["proof_shared"]["steps"][0]["run"].update(command="true"),
            lambda graph: graph["jobs"]["proof_shared"]["steps"][0]["run"].update(shell="/bin/sh"),
        ):
            with self.subTest(edit=edit):
                altered = deepcopy(self.compiled_graph)
                edit(altered)
                self.responses[f"{self.pipeline_path}/config"]["compiled"] = json.dumps(altered)
                with self.assertRaises(ValueError):
                    self.receipt()

    def test_compiled_yaml_parser_or_missing_dependency_fails_safely(self):
        try:
            import yaml
        except ImportError:
            with self.assertRaisesRegex(ValueError, "requires PyYAML"):
                runner.split_load_compiled("version: 2\n")
            return
        self.responses[f"{self.pipeline_path}/config"]["compiled"] = yaml.safe_dump(self.compiled_graph)
        self.assertEqual(self.receipt(), {"shared": 101, "android": 102, "ios": 103})
        for malformed in ("version: 2\nversion: 3\n", "one: &one 2\ntwo: *one\n", "one: !!str 2\n"):
            with self.subTest(malformed=malformed), self.assertRaises(ValueError):
                runner.split_load_compiled(malformed)

    def test_shell_preamble_digest_is_derived_not_an_independent_claim(self):
        changed = {**runner.SPLIT_APPROVED_CONFIG, "step_command_sha256": {
            **runner.SPLIT_APPROVED_CONFIG["step_command_sha256"], "ios": "f" * 64}}
        with patch.object(runner, "SPLIT_APPROVED_CONFIG", changed), self.assertRaises(ValueError):
            self.receipt()

    def test_missing_v2_terminal_is_only_allowed_with_complete_v3_graph(self):
        del self.responses[self.jobs_path]["next_page_token"]
        del self.responses[f"{self.pipeline_path}/workflow"]["next_page_token"]
        del self.responses[self.pipeline_path]["trigger_parameters"]
        self.assertEqual(self.receipt(), {"shared": 101, "android": 102, "ios": 103})
        nested = self.responses[self.search_path]["data"][0]["attributes"]["workflows"]
        del nested["is_truncated"]
        with self.assertRaises(ValueError):
            self.receipt()

    def test_nested_counts_and_approvals_cannot_be_missing_or_contradictory(self):
        for edit in (
            lambda root: root.update(total_count=2),
            lambda root: root.update(is_truncated=True),
            lambda root: root["items"][0]["jobs"].update(is_truncated=True),
            lambda root: root["items"][0]["jobs"].update(total_count=4),
            lambda root: root["items"][0]["jobs"]["items"][2].update(type="approval"),
            lambda root: root["items"][0].update(pending_approvals={"total_count": 1, "items": [{}], "is_truncated": False}),
            lambda root: root["items"][0].update(auto_rerun={"number": 1}),
        ):
            with self.subTest(edit=edit):
                original = deepcopy(self.responses[self.search_path])
                edit(self.responses[self.search_path]["data"][0]["attributes"]["workflows"])
                with self.assertRaises(ValueError):
                    self.receipt()
                self.responses[self.search_path] = original

    def test_workflow_scoped_v3_jobs_match_exact_ids_and_times(self):
        original = deepcopy(self.responses[self.v3_jobs_path])
        for edit in (
            lambda rows: rows.pop(),
            lambda rows: rows[2]["references"]["run"].update(id=self.workflow),
            lambda rows: rows[2]["attributes"].update(ended_at="2026-12-26T20:18:00Z"),
        ):
            with self.subTest(edit=edit):
                self.responses[self.v3_jobs_path] = deepcopy(original)
                edit(self.responses[self.v3_jobs_path]["data"])
                with self.assertRaises(ValueError):
                    self.receipt()

    def test_provider_parameters_serialized_as_strings_are_bound(self):
        self.responses[self.pipeline_path]["trigger_parameters"]["run_pilot"] = "true"
        self.assertEqual(self.receipt()["ios"], 103)

    def test_complete_paginated_job_list_is_verified(self):
        page = self.responses[self.jobs_path]
        third = page["items"].pop()
        page["next_page_token"] = "next /+"
        self.responses[f"{self.jobs_path}?page-token=next+%2F%2B"] = {
            "items": [third], "next_page_token": None,
        }
        self.assertEqual(self.receipt(), {"shared": 101, "android": 102, "ios": 103})

    def test_altered_pipeline_head_never_returns_receipt(self):
        self.responses[self.pipeline_path]["trigger_parameters"]["head"] = "d" * 40
        with self.assertRaises(ValueError):
            self.receipt()

    def test_wrong_identity_or_graph_never_returns_receipt(self):
        jobs = self.responses[self.jobs_path]["items"]
        jobs_detail = f"jobs/{jobs[2]['id']}"
        cases = [
            (self.definition_path, ("config_source", "file_path"), ".circleci/split-config.yml"),
            (self.pipeline_path, ("project_slug",), "github/other/project"),
            (self.pipeline_path, ("state",), "errored"),
            (self.pipeline_path, ("trigger", "type"), "webhook"),
            (self.pipeline_path, ("trigger_parameters", "base"), "d" * 40),
            (self.pipeline_path, ("trigger_parameters", "mode"), "smoke"),
            (self.pipeline_path, ("trigger_parameters", "run_pilot"), 1),
            (self.pipeline_path, ("trigger_parameters", "android_sdk_licenses"), "not-approved"),
            (self.pipeline_path, ("trigger_parameters", "unapproved"), "extra"),
            (self.pipeline_path, ("vcs", "revision"), "d" * 40),
            (self.pipeline_path, ("created_at",), "2026-12-24T20:00:00Z"),
            (f"{self.pipeline_path}/values", ("pipeline.definition.id",), self.workflow),
            (f"{self.pipeline_path}/config", ("source",), self.source + "# changed"),
            (f"{self.pipeline_path}/config", ("compiled",), self.compiled.replace('"resource_class": "small"', '"resource_class": "large"')),
            (f"{self.pipeline_path}/config", ("compiled",), self.compiled.replace(self.head, self.base)),
            (f"{self.pipeline_path}/config", ("setup-config",), "dynamic setup"),
            (f"{self.pipeline_path}/workflow", ("items",), []),
            (f"{self.pipeline_path}/workflow", ("items",), [
                self.responses[f"{self.pipeline_path}/workflow"]["items"][0],
                self.responses[f"{self.pipeline_path}/workflow"]["items"][0],
            ]),
            (f"{self.pipeline_path}/workflow", ("items", 0, "name"), "some_other_workflow"),
            (f"{self.pipeline_path}/workflow", ("items", 0, "status"), "canceled"),
            (self.jobs_path, ("items",), jobs[:2]),
            (self.jobs_path, ("items",), [jobs[0], jobs[1], jobs[1]]),
            (self.jobs_path, ("items", 2, "name"), "proof_noop"),
            (self.jobs_path, ("items", 2, "type"), "approval"),
            (self.jobs_path, ("items", 2, "status"), "skipped"),
            (self.jobs_path, ("items", 2, "job_number"), 101),
            (self.jobs_path, ("items", 2, "id"), jobs[0]["id"]),
            (self.jobs_path, ("items", 2, "dependencies"), [jobs[0]["id"]]),
            (self.jobs_path, ("items", 2, "stopped_at"), jobs[2]["started_at"]),
            (jobs_detail, ("project_id",), self.workflow),
            (jobs_detail, ("pipeline_id",), self.workflow),
            (jobs_detail, ("workflow_id",), self.pipeline),
            (jobs_detail, ("status",), "failed"),
            (jobs_detail, ("type",), "approval"),
            (jobs_detail, ("job_number",), 1030),
            (jobs_detail, ("started_at",), "2026-12-26T20:03:00Z"),
            (self.jobs_path, ("next_page_token",), ""),
        ]
        original = deepcopy(self.responses)
        for endpoint, path, value in cases:
            with self.subTest(endpoint=endpoint, path=path, value=str(value)[:80]):
                self.responses = deepcopy(original)
                parent = self.responses[endpoint]
                for key in path[:-1]:
                    parent = parent[key]
                parent[path[-1]] = value
                with self.assertRaises(ValueError):
                    self.receipt()

    def test_provider_job_steps_are_required_and_cannot_be_ssh_or_noop(self):
        job = self.responses[self.jobs_path]["items"][2]
        endpoint = f"v3/jobs/{job['id']}"
        original = deepcopy(self.responses[endpoint])
        case_paths = [
            (("data", "attributes", "parallel_executions"), []),
            (("data", "attributes", "parallel_executions", 0, "index"), 1),
            (("data", "attributes", "outcome"), "failed"),
            (("data", "attributes", "warnings"), [{"type": "warning", "message": "SSH rerun"}]),
            (("data", "references", "pipeline", "id"), self.workflow),
            (("data", "attributes", "parallel_executions", 0, "steps", 0, "name"), "Enable SSH"),
            (("data", "attributes", "parallel_executions", 0, "steps", 1, "command"), "true"),
            (("data", "attributes", "parallel_executions", 0, "steps", 2, "command"), "true"),
            (("data", "attributes", "parallel_executions", 0, "steps", 2, "exit_code"), 1),
            (("data", "attributes", "parallel_executions", 0, "steps", 2, "outcome"), "not_run"),
            (("data", "attributes", "parallel_executions", 0, "steps", 2, "auto_rerun"), {"number": 1}),
            (("data", "attributes", "parallel_executions", 0, "steps"), []),
        ]
        for path, value in case_paths:
            with self.subTest(path=path):
                self.responses[endpoint] = deepcopy(original)
                item = self.responses[endpoint]
                for key in path[:-1]:
                    item = item[key]
                item[path[-1]] = value
                with self.assertRaises(ValueError):
                    self.receipt()
        self.responses[endpoint] = deepcopy(original)
        self.responses[endpoint]["data"]["attributes"]["parallel_executions"] *= 2
        with self.assertRaises(ValueError):
            self.receipt()

    def test_duplicate_page_token_and_api_failure_fail_closed(self):
        self.responses[self.jobs_path]["next_page_token"] = "again"
        self.responses[f"{self.jobs_path}?page-token=again"] = {
            "items": [], "next_page_token": "again",
        }
        with self.assertRaises(ValueError):
            self.receipt()
        self.fetch.side_effect = ValueError("read failed")
        with self.assertRaises(ValueError):
            self.receipt()

    def test_unapproved_configuration_refuses_provider_reads(self):
        with patch.object(runner, "SPLIT_APPROVED_CONFIG", {}), self.assertRaises(ValueError):
            self.receipt()
        self.fetch.assert_not_called()


class SplitCandidateTests(unittest.TestCase):
    def setUp(self):
        self.head, self.base = "a" * 40, "b" * 40
        self.branch = "dot/one-pr"
        self.responses = {
            "pulls/302": {
                "number": 302, "state": "open",
                "head": {"sha": self.head, "ref": self.branch, "repo": {"full_name": runner.REPO}},
                "base": {"sha": self.base, "ref": "main", "repo": {"full_name": runner.REPO}},
            },
            "git/ref/heads/main": {
                "ref": "refs/heads/main", "object": {"type": "commit", "sha": self.base},
            },
            "git/ref/heads/dot%2Fone-pr": {
                "ref": f"refs/heads/{self.branch}", "object": {"type": "commit", "sha": self.head},
            },
        }
        self.enterContext(patch.object(runner, "split_github_get", side_effect=lambda path: self.responses[path]))
        self.clean = self.enterContext(patch.object(runner, "clean_head", return_value=self.base))
        self.git = self.enterContext(patch.object(
            runner, "git", side_effect=lambda *args: "" if args[0] == "for-each-ref" else self.head,
        ))
        self.ancestor = self.enterContext(patch.object(runner.subprocess, "run", return_value=Mock(returncode=0)))

    def test_reads_exact_live_pr_metadata_from_trusted_main(self):
        self.assertEqual(runner.read_split_candidate(302), (self.head, self.base))
        self.ancestor.assert_called_once_with(
            ["git", "--no-replace-objects", "merge-base", "--is-ancestor", self.base, self.head], cwd=runner.ROOT,
        )

    def test_stale_or_foreign_candidate_and_untrusted_controller_fail_closed(self):
        self.responses["git/ref/heads/main"]["object"]["sha"] = "c" * 40
        with self.assertRaises(ValueError):
            runner.read_split_candidate(302)
        self.responses["git/ref/heads/main"]["object"]["sha"] = self.base
        self.responses["pulls/302"]["head"]["repo"]["full_name"] = "fork/Hadithly"
        with self.assertRaises(ValueError):
            runner.read_split_candidate(302)
        self.responses["pulls/302"]["head"]["repo"]["full_name"] = runner.REPO
        self.clean.return_value = self.head
        with self.assertRaises(ValueError):
            runner.read_split_candidate(302)

    def test_changed_gate_and_non_strict_policy_do_not_pass(self):
        self.ancestor.return_value.returncode = 1
        with self.assertRaises(ValueError):
            runner.check_split_unchanged_gate(self.base, self.head)
        paths = self.ancestor.call_args.args[0]
        for gate_path in ("backend/package.json", "scripts", "android/app/build.gradle.kts", "ios/Hadithly.xcodeproj"):
            self.assertIn(gate_path, paths)
        for required in (None, {"strict": False, "contexts": [runner.STATUS]}, {"strict": True, "contexts": []}):
            with self.subTest(required=required), patch.object(
                runner, "split_github_get", return_value={"required_status_checks": required},
            ):
                with self.assertRaises(ValueError):
                    runner.check_split_branch_policy()


class SplitReadTransportTests(unittest.TestCase):
    def test_authenticated_fixed_origin_read_refuses_redirect_and_errors(self):
        self.assertIsNone(runner.RejectCircleRedirect().redirect_request(None, None, 302, "", {}, "https://other.invalid"))
        with patch.object(runner, "build_opener") as factory:
            opener = factory.return_value
            response = opener.open.return_value.__enter__.return_value
            response.status, response.read.return_value = 200, b'{"ok":true}'
            fetch = runner.circleci_reader("synthetic-read-token")
            self.assertEqual(fetch("pipeline/fixture"), {"ok": True})
            request = opener.open.call_args.args[0]
            self.assertEqual(request.get_method(), "GET")
            self.assertEqual(request.full_url, "https://circleci.com/api/v2/pipeline/fixture")
            self.assertEqual(request.get_header("Circle-token"), "synthetic-read-token")
            fetch(f"v3/jobs/{CircleSplitReceiptTests.pipeline}")
            request = opener.open.call_args.args[0]
            self.assertEqual(request.full_url, f"https://circleci.com/api/v3/jobs/{CircleSplitReceiptTests.pipeline}")
            self.assertEqual(request.get_header("Authorization"), "Bearer synthetic-read-token")
            self.assertIsNone(request.get_header("Circle-token"))
            search = {"scope": {"project_ids": [runner.SPLIT_PROJECT_ID],
                                 "from": "2026-12-26T20:00:00Z", "to": "2026-12-26T20:02:00Z"},
                      "filter": "pipeline.number == 17", "order_by": "", "page": {"limit": 1, "cursor": ""},
                      "include": ["workflows.jobs", "workflows.pending_approvals"]}
            fetch("v3/runs/search", search)
            request = opener.open.call_args.args[0]
            self.assertEqual(request.get_method(), "POST")
            self.assertEqual(request.full_url, "https://circleci.com/api/v3/runs/search")
            self.assertEqual(request.get_header("Authorization"), "Bearer synthetic-read-token")
            self.assertEqual(json.loads(request.data), search)
            with self.assertRaises(ValueError):
                fetch("v3/runs", search)
            with self.assertRaises(ValueError):
                fetch("v3/runs/search", {**search, "filter": ""})
            opener.open.side_effect = OSError("synthetic-read-token must not leak")
            with self.assertRaises(ValueError) as error:
                fetch("pipeline/fixture")
            self.assertNotIn("synthetic-read-token", str(error.exception))


class SplitPublishingTests(unittest.TestCase):
    def setUp(self):
        home = self.enterContext(tempfile.TemporaryDirectory())
        self.enterContext(patch.object(runner.Path, "home", return_value=Path(home)))
        self.enterContext(patch.dict(os.environ, {"HADITHLY_CIRCLECI_READ_TOKEN": "synthetic"}))
        self.args = argparse.Namespace(pr=302, split_pipeline=CircleSplitReceiptTests.pipeline)
        self.candidate = (CircleSplitReceiptTests.head, CircleSplitReceiptTests.base)
        self.read = Mock(return_value=self.candidate)
        self.scope = Mock(return_value="all")
        self.gate = Mock()
        self.evidence = Mock(return_value={"shared": 101, "android": 102, "ios": 103})
        self.status = Mock()
        self.commands = Mock()
        self.fetch = Mock()
        for name, mock in (
            ("split_pins", Mock(return_value={})), ("circleci_reader", Mock(return_value=self.fetch)),
            ("read_split_candidate", self.read), ("check_scope", self.scope),
            ("check_split_branch_policy", self.gate), ("verify_circleci_split", self.evidence),
            ("check_split_unchanged_gate", Mock()),
            ("publish", self.status), ("run", self.commands),
            ("check_commit_identity", Mock()), ("check_document_links", Mock()), ("check_backend_lock", Mock()),
        ):
            self.enterContext(patch.object(runner, name, mock))

    def test_success_only_after_all_receipts_and_fresh_git_and_branch_checks(self):
        def assert_safe(head, state, description):
            self.assertEqual((head, state), (self.candidate[0], "success"))
            self.assertIn("verified split", description)
            self.assertEqual(self.read.call_count, 2)
            self.assertEqual(self.gate.call_count, 2)
            self.evidence.assert_called_once()
            self.assertNotIn("HADITHLY_CIRCLECI_READ_TOKEN", os.environ)
        self.status.side_effect = assert_safe
        runner.verify_split(self.args)
        self.status.assert_called_once()

    def test_failed_provider_receipt_never_publishes_any_status(self):
        self.evidence.side_effect = ValueError("No iOS receipt")
        with self.assertRaises(ValueError):
            runner.verify_split(self.args)
        self.status.assert_not_called()

    def test_missing_group_or_changed_policy_never_publishes(self):
        self.evidence.return_value = {"shared": 101, "android": 102}
        with self.assertRaises(ValueError):
            runner.verify_split(self.args)
        self.status.assert_not_called()
        self.evidence.return_value = {"shared": 101, "android": 102, "ios": 103}
        self.gate.side_effect = ValueError("Policy changed")
        with self.assertRaises(ValueError):
            runner.verify_split(self.args)
        self.status.assert_not_called()

    def test_non_all_scope_and_changed_gate_do_not_read_provider(self):
        self.scope.return_value = "ios"
        with self.assertRaises(ValueError):
            runner.verify_split(self.args)
        self.evidence.assert_not_called()
        self.scope.return_value = "all"
        with patch.object(runner, "check_split_unchanged_gate", side_effect=ValueError("changed gate")):
            with self.assertRaises(ValueError):
                runner.verify_split(self.args)
        self.evidence.assert_not_called()
        self.status.assert_not_called()

    def test_moved_base_after_receipts_never_publishes(self):
        self.read.side_effect = [self.candidate, (self.candidate[0], "d" * 40)]
        with self.assertRaises(ValueError):
            runner.verify_split(self.args)
        self.status.assert_not_called()


class CacheArgumentTests(unittest.TestCase):
    def test_stock_cli_does_not_expose_split_token_to_candidate_checks(self):
        def verify(_):
            self.assertNotIn("HADITHLY_CIRCLECI_READ_TOKEN", os.environ)
        with (
            patch.dict(os.environ, {"HADITHLY_CIRCLECI_READ_TOKEN": "synthetic"}),
            patch.object(sys, "argv", ["local-ci.py", "--pr", "3"]),
            patch.object(runner, "verify", side_effect=verify),
            patch.object(sys, "dont_write_bytecode"),
        ):
            runner.main()

    def test_cache_default_override_and_isolation(self):
        default = Path.home() / "Library" / "Caches" / "Hadithly" / f"DerivedData-{quality.XCODE_BUILD}"
        for flags, expected in [
            ([], default),
            (["--ios-derived-data", "custom"], Path("custom")),
            (["--ios-worktree-cache"], None),
        ]:
            with (
                patch.object(sys, "argv", ["local-ci.py", "--pr", "3", *flags]),
                patch.object(runner, "verify") as verify,
                patch.object(sys, "dont_write_bytecode"),
            ):
                runner.main()
                self.assertEqual(verify.call_args.args[0].ios_derived_data, expected)


if __name__ == "__main__":
    unittest.main()

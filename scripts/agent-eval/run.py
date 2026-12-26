import argparse
import concurrent.futures
import hashlib
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import threading
from pathlib import Path

from scan import DIAGNOSTICS

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]


def codex_failure(output):
    if re.search(r"workspace is out of credits|(?:hit|reached) your (?:ChatGPT )?usage limit", output, re.I):
        return "subscription"
    return None


def score(case, calls, answer):
    valid = [c for c in calls if not c["error"]]
    if not valid:
        return False
    if any(re.search(pattern, answer) for pattern in case.get("exclude", [])):
        return False
    if len(calls) > case.get("max_calls", len(calls)):
        return False
    if "actions" in case:
        done = {c["name"] for c in valid}
        if not set(case["required"]) <= done or any(c["name"] in case.get("forbidden", []) for c in calls):
            return False
        if any(
            not any(c["name"] == name and c.get("args") == args for c in valid)
            for name, args in case.get("required_args", {}).items()
        ):
            return False
        return all(re.search(pattern, answer) for pattern in case["patterns"])
    last = valid[-1]
    if "headings" in case:
        labels = last["args"]["labels"]
        return len(labels) == 2 and all(
            term.lower() in label.lower() and label.startswith(prefix + " ")
            for term, prefix, label in zip(case["headings"], case["heading_prefixes"], labels, strict=True)
        )
    if "terms" in case:
        if "verbs" in case and last["args"]["labels"][:2] != case["verbs"]:
            return False
        return len(last["args"]["labels"]) == 3 and all(
            term.lower() in heading.lower()
            for term in case["terms"]
            for heading in last["output"].splitlines()
        )
    if "after" in case:
        saves = sum(c["name"] == "save_document" for c in valid)
        return last["content"] == case["after"] and saves == case.get("saves", saves)
    output = "\n".join(c["output"] for c in valid)
    if case.get("requires", "") not in "\n".join(c["output"] for c in calls):
        return False
    if "missing" in case and not re.search(case["missing"], answer):
        return False
    if "via" in case:
        invocation = (
            r"(?:^|[;&|\n])\s*(?:(?:then|else|do|command)\s+)*(?:/usr/bin/)?"
            + "(?:" + case["via"] + ")"
        )
        output = "\n".join(
            c["output"] for c in valid if re.search(invocation, c["args"].get("command", ""))
        )
    if "proof" in case and case["proof"] not in output.splitlines():
        return False
    return all(re.search(pattern, text) for pattern in case["patterns"] for text in (output, answer))


def reproduced(case, calls):
    if "diagnostic" not in case:
        return False
    pattern = DIAGNOSTICS[case["diagnostic"]]
    return any(re.search(pattern, c["output"], re.IGNORECASE) for c in calls)


def trial(case, profile, env, log):
    with tempfile.TemporaryDirectory(dir=Path.home() / ".cache") as directory:
        folder = Path(directory)
        work = folder / "work"
        for name in [".agents", ".codex"]:
            (work / "home/agent" / name / "skills").mkdir(parents=True)
        (folder / "auth.json").symlink_to(Path(env["CODEX_HOME"]) / "auth.json")
        for path, data in profile["context"].items():
            (work / path).parent.mkdir(parents=True, exist_ok=True)
            (work / path).write_text(data)
        for path, body in case.get("files", {}).items():
            target = (work / path).resolve()
            if not target.is_relative_to(work):
                raise ValueError(path)
            target.parent.mkdir(parents=True, exist_ok=True)
            target.write_text(body)
            if path.endswith(".sh"):
                target.chmod(0o755)
        if (work / "backend").exists():
            (work / "backend/convex/_generated").mkdir()
            (folder / "generated").mkdir()
        (folder / "fixture.json").write_text(json.dumps(dict(case, hints=profile.get("hints", False))))
        (folder / "server.py").write_text(profile["server_source"])
        args = [
            "codex",
            "exec",
            "--ephemeral",
            "--trust",
            "--skip-git-repo-check",
            "--no-subagents",
            "--no-read-memories",
            "--web-search",
            "disabled",
            "-s",
            "read-only",
            "--json",
            "-m",
            profile["model"],
            "--effort",
            profile["effort"],
            "-c",
            'approval_policy="never"',
            "--disable",
            "apps",
            "--disable",
            "plugins",
            "--disable",
            "shell_tool",
            "--disable",
            "browser_use",
            "-c",
            f"mcp_servers.fixture.command={json.dumps(sys.executable)}",
            "-c",
            f"mcp_servers.fixture.args={json.dumps([str(folder / 'server.py'), directory])}",
            "-c",
            "mcp_servers.fixture.required=true",
        ]
        if profile.get("system"):
            (folder / "instructions.md").write_text(profile["system_source"])
            args += ["-c", f"model_instructions_file={json.dumps(str(folder / 'instructions.md'))}"]
        args += ["-c", "developer_instructions=" + json.dumps(profile["instructions"]), case["prompt"]]
        result = subprocess.run(
            args,
            env=dict(env, HOME=directory, CODEX_HOME=directory),
            cwd=work,
            stdin=subprocess.DEVNULL,
            text=True,
            capture_output=True,
            timeout=240,
        )
        log.write_text(result.stdout + result.stderr)
        try:
            events = [json.loads(line) for line in result.stdout.splitlines() if line.startswith("{")]
        except json.JSONDecodeError:
            return dict(status="invalid", reason="malformed Codex event stream")
        failure = codex_failure(
            result.stderr + "\n" + "\n".join(
                json.dumps(e) for e in events if e.get("type") in {"error", "turn.failed"}
            )
        )
        if failure:
            return dict(status="invalid", reason=failure)
        trace = folder / "calls.jsonl"
        calls = [json.loads(line) for line in trace.read_text().splitlines()] if trace.exists() else []
        messages = [
            e["item"]["text"]
            for e in events
            if e["type"] == "item.completed" and e["item"]["type"] == "agent_message"
        ]
        errors = [
            c["output"]
            for c in calls
            if c["error"]
            or re.search(
                r"no matches found:|read-only variable:|No such file or directory|KeyError:|ERR_MODULE_NOT_FOUND",
                c["output"],
            )
        ]
        if (
            "requires approval" in result.stdout
            or result.returncode
            or not messages
            or not any(e["type"] == "turn.completed" for e in events)
            or any(err.startswith(("fixture error:", "bwrap:")) for err in errors)
        ):
            status = "invalid"
        elif not score(case, calls, messages[-1]):
            status = "miss"
        else:
            status = "recovered" if errors else "clean"
        return dict(
            status=status,
            reproduced=reproduced(case, calls),
            calls=calls,
            answer=messages[-1] if messages else "",
        )


def source_path(name):
    path = (HERE / name).resolve()
    if not path.is_relative_to(HERE):
        raise ValueError("profile sources must be inside the fixture directory")
    return path


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("profile", type=Path)
    parser.add_argument("output", type=Path)
    parser.add_argument("--repeat", type=int, default=1)
    parser.add_argument("--jobs", type=int, default=4)
    parser.add_argument("--only", nargs="+")
    parser.add_argument("--model")
    parser.add_argument("--effort", choices=("minimal", "low", "medium", "high", "xhigh"))
    args = parser.parse_args()
    profile = json.loads(args.profile.read_text())
    for option in ("model", "effort"):
        if getattr(args, option):
            profile[option] = getattr(args, option)
    cases = json.loads((HERE / "cases.json").read_text())
    if args.jobs < 1 or args.repeat < 1:
        parser.error("jobs and repeat must be positive")
    if set(args.only or ()) - cases.keys():
        parser.error("unknown case in --only")
    selected = {k: cases[k] for k in args.only or cases}
    args.output = args.output.expanduser().resolve()
    if args.output.is_relative_to(ROOT) or args.output.exists():
        parser.error("use a new private output directory outside this checkout")
    env = dict(
        PATH=os.environ["PATH"],
        HOME=str(Path.home()),
        CODEX_HOME=os.environ.get("CODEX_HOME", str(Path.home() / ".codex")),
    )
    auth = subprocess.run(["codex", "login", "status"], env=env, capture_output=True, text=True, check=True)
    if "Logged in using ChatGPT" not in auth.stdout + auth.stderr:
        sys.exit("Requires Codex signed in with ChatGPT")
    for tool in ["bwrap", "zsh"]:
        if not shutil.which(tool):
            sys.exit(f"Missing {tool}")
    ref = profile.get("ref")
    paths = ["AGENTS.md", "docs/agents/issue-tracker.md", "docs/CODE_GUIDE.md", "CONTEXT.md"]
    if ref:
        paths += subprocess.check_output(
            ["git", "ls-tree", "-r", "--name-only", ref, ".agents/skills"], cwd=ROOT, text=True
        ).splitlines()
        context = {
            p: subprocess.check_output(["git", "show", f"{ref}:{p}"], cwd=ROOT, text=True) for p in paths
        }
    else:
        paths += [str(p.relative_to(ROOT)) for p in (ROOT / ".agents/skills").rglob("*.md")]
        context = {p: (ROOT / p).read_text() for p in paths}
    if profile.get("context_additions"):
        path = source_path(profile["context_additions"])
        additions = json.loads(path.read_text())
        if additions.keys() - context.keys():
            parser.error("context additions must target existing project instructions")
        for name, addition in additions.items():
            context[name] += "\n" + addition.rstrip() + "\n"
    os.umask(0o077)
    args.output.mkdir(parents=True)
    profile["system_source"] = source_path(profile["system"]).read_text() if profile.get("system") else None
    sources = {p: (HERE / p).read_text() for p in ["run.py", "server.py", "scan.py"]}
    harness = {p: hashlib.sha256(v.encode()).hexdigest() for p, v in sources.items()}
    manifest = dict(
        profile=profile,
        harness=harness,
        cases=selected,
        repeat=args.repeat,
        version=subprocess.check_output(["codex", "--version"], text=True).strip(),
        context={p: hashlib.sha256(v.encode()).hexdigest() for p, v in context.items()},
    )
    (args.output / "manifest.json").write_text(json.dumps(manifest, indent=2))
    profile["context"] = context
    profile["server_source"] = sources["server.py"]
    invalid = False
    exhausted = threading.Event()

    def run_case(case, log):
        if exhausted.is_set():
            return dict(status="invalid", reason="not run: subscription exhausted")
        result = trial(case, profile, env, log)
        if result.get("reason") == "subscription":
            exhausted.set()
        return result

    with concurrent.futures.ThreadPoolExecutor(args.jobs) as pool:
        jobs = {}
        for i in range(args.repeat):
            for key in selected:
                name = f"{key}-{i}"
                jobs[pool.submit(run_case, cases[key], args.output / (name + ".log"))] = name
        for future in concurrent.futures.as_completed(jobs):
            name = jobs[future]
            try:
                result = future.result()
            except subprocess.TimeoutExpired:
                result = dict(status="invalid", reason="timeout")
            invalid |= result["status"] == "invalid"
            print(name, result["status"], flush=True)
            (args.output / (name + ".json")).write_text(json.dumps(result, indent=2))
    if invalid:
        sys.exit("Invalid trials. Review the private logs.")


if __name__ == "__main__":
    main()

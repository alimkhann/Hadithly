import json
import shutil
import subprocess
import sys
from pathlib import Path


def tool(name, description, **fields):
    return dict(
        name=name,
        annotations=dict(readOnlyHint=name == "get_document", openWorldHint=False, destructiveHint=False),
        description=description,
        inputSchema=dict(type="object", properties=fields, required=list(fields), additionalProperties=False),
    )


STRING = {"type": "string"}


def contracts(case):
    if "actions" in case:
        entries = []
        for name, action in case["actions"].items():
            fields = {
                k: STRING if isinstance(v, str) else {"type": "integer"}
                for k, v in action.items()
                if k != "result"
            }
            entries.append(tool(name, name.replace("_", " "), **fields))
        return entries
    if "terms" in case or "headings" in case:
        return [
            tool(
                "update_running_summary",
                "Set [running heading, finished heading] or [present verb, past verb, shared object].",
                labels={"type": "array", "items": STRING},
            )
        ]
    if "before" in case:
        return [
            tool("get_document", "Read a document.", id=STRING),
            tool(
                "save_document",
                "Atomically replace unique exact text.",
                id=STRING,
                patch={
                    "type": "array",
                    "items": tool(
                        "replace",
                        "",
                        op={"enum": ["replace"], "type": "string"},
                        old_string=STRING,
                        new_string=STRING,
                    )["inputSchema"],
                },
            ),
        ]
    return [
        tool(
            "shell",
            f"Run a {case.get('shell', 'bash')} command in the fixture checkout. HOME is /home/agent.",
            command=STRING,
        )
    ]


def tools(case):
    entries = contracts(case)
    if case.get("hints"):
        hints = {
            "update_running_summary": " Each rendered heading must fit on one line within 50 characters. For three labels, count the longer verb plus a space plus the shared object. Prefer short objects.",
            "save_document": " Read first. Copy the source exactly into old_string. Use the requested replacement verbatim in new_string. Preserve surrounding formatting. Include adjacent lines for repeated phrases and skip unchanged text.",
            "shell": " Check file existence before reading optional paths. Expand skill roots from the catalog. Use find for uncertain locations.",
        }
        if case.get("shell") == "zsh":
            hints["shell"] += (
                " zsh aborts unmatched patterns. Use *(N) for optional matches. The status variable is read-only."
            )
        for entry in entries:
            entry["description"] += hints.get(entry["name"], "")
    return entries


def shell(root, name, command):
    args = [
        "bwrap",
        "--unshare-all",
        "--die-with-parent",
        "--new-session",
        "--clearenv",
        "--setenv",
        "PATH",
        "/usr/bin",
        "--setenv",
        "HOME",
        "/home/agent",
        "--ro-bind",
        "/usr",
        "/usr",
        "--symlink",
        "usr/bin",
        "/bin",
        "--symlink",
        "usr/lib",
        "/lib",
        "--symlink",
        "usr/lib",
        "/lib64",
        "--dev",
        "/dev",
        "--proc",
        "/proc",
        "--tmpfs",
        "/tmp",
        "--ro-bind",
        str(root),
        "/work",
        "--ro-bind",
        str(root / "home/agent"),
        "/home/agent",
        "--chdir",
        "/work",
    ]
    args += ["--symlink", "/work", str(root)]
    if (root / "backend").exists():
        args += [
            "--bind",
            str(root.parent / "generated"),
            "/work/backend/convex/_generated",
            "--setenv",
            "npm_config_cache",
            "/tmp/npm",
        ]
    if name == "zsh":
        args += ["--ro-bind", shutil.which("zsh"), "/zsh"]
        for path in ["swift", "swiftc"]:
            args += ["--ro-bind", "/usr/bin/true", "/opt/tools/" + path]
        name = "/zsh"
    result = subprocess.run(
        [*args, name, "-c", command], stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, timeout=10
    )
    return result.returncode != 0, result.stdout[:5000]


def call(case, root, name, args):
    if "actions" in case:
        action = case["actions"][name]
        result = action["result"]
        if isinstance(result, dict):
            value = result.get(str(args.get("number")))
            return value is None, value or "Missing PR"
        if args != {k: v for k, v in action.items() if k != "result"}:
            return True, "Parameter validation failed"
        if name == "read_skill":
            result = (root / ".agents/skills" / result / "SKILL.md").read_text()
        return False, result
    if name == "shell":
        return shell(root, case.get("shell", "bash"), args["command"])
    if name == "update_running_summary":
        labels = args["labels"]
        if len(labels) == 3:
            labels = [verb + " " + labels[2] for verb in labels[:2]]
        if len(labels) != 2 or any(
            not s.strip() or len(s) > 50 or any(c in s for c in "\r\n") for s in labels
        ):
            return True, "Provide single-line headings between 1 and 50 characters."
        return False, "\n".join(labels)
    if args["id"] != "D7":
        return True, "Missing document"
    content = case["content"]
    if name == "get_document":
        return False, content
    for change in args["patch"]:
        old, new = change["old_string"], change["new_string"]
        if change["op"] != "replace" or not old or old not in content:
            return True, "Patch failed, nothing was saved. old_string not found in the current content."
        if old == new:
            return True, "No changes to apply"
        if content.count(old) > 1:
            return True, "Found multiple matches"
        content = content.replace(old, new)
    case["content"] = content
    return False, "Saved"


def serve(folder):
    case = json.loads((folder / "fixture.json").read_text())
    case["content"] = case.get("before")
    for line in sys.stdin:
        request = json.loads(line)
        if "id" not in request:
            continue
        method = request["method"]
        reply = {"jsonrpc": "2.0", "id": request["id"]}
        if method == "initialize":
            reply["result"] = dict(
                protocolVersion=request["params"]["protocolVersion"],
                capabilities={"tools": {}},
                serverInfo={"name": "fixture", "version": "1"},
            )
        elif method == "tools/list":
            reply["result"] = {"tools": tools(case)}
        elif method == "tools/call":
            params = request["params"]
            name, args = params["name"], params["arguments"]
            try:
                error, output = call(case, folder / "work", name, args)
            except Exception as exc:
                error, output = True, f"fixture error: {exc}"
            with (folder / "calls.jsonl").open("a") as log:
                print(
                    json.dumps(
                        dict(name=name, args=args, error=error, output=output, content=case["content"])
                    ),
                    file=log,
                )
            reply["result"] = {"content": [{"type": "text", "text": output or "(empty)"}], "isError": error}
        elif method == "ping":
            reply["result"] = {}
        else:
            reply["error"] = {"code": -32601, "message": "Unknown method"}
        print(json.dumps(reply), flush=True)


if __name__ == "__main__":
    serve(Path(sys.argv[1]))

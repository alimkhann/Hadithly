import argparse
import json
import re
import sqlite3
from collections import Counter, defaultdict
from pathlib import Path

DIAGNOSTICS = {
    "optional": r"zsh:.*no matches found:",
    "status": r"read-only variable: status",
    "stale": r"SKILL\.md.*(?:No such file or directory|not found)",
    "volume": r"KeyError: ['\"]arabicnumber['\"]",
    "bootstrap": r"(?:Cannot find module|Failed to load url|Could not resolve).*_generated/",
    "anchor": r"(?:old_string|anchor).*not found|Could not find oldString",
    "duplicate": r"Found multiple matches",
    "noop": r"oldString and newString are identical|No changes to apply",
    "summary": r"Provide single-line headings between 1 and 50 characters",
}


def connect(path):
    uri = path.resolve().as_uri() + "?mode=ro"
    if not Path(str(path) + "-wal").exists():
        uri += "&immutable=1"
    return sqlite3.connect(uri, uri=True)


def codex(home):
    with connect(home / "state_5.sqlite") as state, connect(home / "thread_history_1.sqlite") as db:
        threads = state.execute("""
            SELECT id FROM threads
            WHERE lower(cwd) LIKE '%/hadithly%' OR lower(git_origin_url) LIKE '%/hadithly.git'
               OR lower(git_origin_url) LIKE '%/hadithly'
        """)
        for (thread,) in threads:
            yield thread, ""
            for (raw,) in db.execute(
                """
                SELECT item_json FROM thread_items WHERE thread_id=?
                AND item_type IN ('commandExecution', 'mcpToolCall')
            """,
                (thread,),
            ):
                item = json.loads(raw)
                if item.get("status") != "failed":
                    continue
                if item["type"] == "commandExecution":
                    yield thread, item.get("aggregatedOutput") or ""
                elif item.get("tool", "").split(".")[-1] in ("update_running_summary", "save_document"):
                    yield thread, json.dumps([item.get("error"), item.get("result")])


def opencode(path):
    with connect(path) as db:
        yield from db.execute("""
            SELECT s.id, coalesce(json_extract(p.data,'$.state.error'),'')
            FROM session s LEFT JOIN part p ON p.session_id=s.id
              AND json_extract(p.data,'$.state.status')='error'
              AND json_extract(p.data,'$.tool')='edit'
            WHERE lower(s.directory) LIKE '%/hadithly%'
        """)


def aggregate(records):
    threads = set()
    counts = Counter()
    affected = defaultdict(set)
    for thread, output in records:
        threads.add(thread)
        for key, pattern in DIAGNOSTICS.items():
            if re.search(pattern, output, re.IGNORECASE):
                counts[key] += 1
                affected[key].add(thread)
    return dict(
        sessions=len(threads),
        matches={k: dict(events=counts[k], sessions=len(affected[k])) for k in sorted(counts)},
    )


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--codex-home", type=Path, default=Path.home() / ".codex")
    parser.add_argument("--opencode-db", type=Path)
    args = parser.parse_args()
    records = opencode(args.opencode_db) if args.opencode_db else codex(args.codex_home)
    print(json.dumps(aggregate(records), indent=2))

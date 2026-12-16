#!/usr/bin/env python3
"""Capture read-only Convex usage or summarize a retained local log."""

import argparse
import json
import re
import subprocess
import tempfile
from datetime import datetime, timezone
from pathlib import Path

METRIC_UNITS = {
    "functionCalls": "calls",
    "databaseIoGb": "GB",
    "dataEgressGb": "GB",
    "searchQueryGb": "Query-GB",
    "actionComputeConvexGbHours": "GB-hours",
    "actionComputeNodeJsGbHours": "GB-hours",
    "actionComputeCpuGbHours": "GB-hours",
    "queryMutationComputeGbHours": "GB-hours",
    "aiGatewayCostDollars": "dollars",
}

MAX_TELEMETRY_VALUE = (1 << 64) - 1

LOG_COUNTERS = (
    "databaseIoReadBytes", "databaseIoWriteBytes", "networkEgressBytes", "databaseReadDocuments",
    "databaseWriteDocuments", "databaseWriteIndexRows", "storageReadBytes", "storageWriteBytes",
)
LAYERED_GET = re.compile(r"GET /content/layered(?:/\*?|(?:/[0-9a-f]{64}){3})?")
OBSERVED_FUNCTIONS = frozenset({
    "actions/daily:getDailyHadith", "actions/daily:getDailyWidgetPayload", "actions/daily:sendDueDailyPushes",
    "actions/hadithData:getCollectionOutline", "actions/hadithData:getReaderPage", "actions/hadithData:listBooks",
    "collections:getOutline", "collections:list", "hadiths:listByCollection", "hadiths:listByVolume",
    "hadiths:listDailyCandidates", "hadiths:resolveCanonicalLink", "hadiths:search", "hadiths:searchEnglish",
    "translations:getReaderDefaults",
    "layeredContent:authorizeLayeredArtifact", "layeredContent:getLayeredContents",
    "layeredContent:getLayeredInstalledAccess", "layeredContent:getLayeredManifest",
    "layeredContent:getLayeredReadingTranslation", "layeredContent:getLayeredSearchIndexes",
    "layeredContent:listLayeredCatalog", "layeredContent:listLayeredLocales",
    "library:listCollectionProgressSummaries", "library:listReadingProgressDetailed", "library:listSavedSnapshot",
    "librarySync:positionsSnapshot", "librarySync:savedSnapshot", "librarySync:savedHead",
    "librarySync:savedFactsPage", "librarySync:savedReference", "librarySync:savedText",
    "offlineDumps:getOfflineManifests",
})


def valid_amount(value):
    return type(value) in (int, float) and 0 <= value <= MAX_TELEMETRY_VALUE


def read_usage(backend, args):
    command = [
        str(backend / "node_modules/.bin/convex"),
        "deployment", "usage", "--deployment", args.deployment, "--json",
    ]
    try:
        result = subprocess.run(
            command, cwd=backend, stdin=subprocess.DEVNULL,
            capture_output=True, text=True, timeout=45,
        )
        if result.returncode:
            raise ValueError(f"Convex usage command failed with exit {result.returncode}")
        raw = json.loads(result.stdout)
        seed_status = raw["seedStatus"]
        if seed_status not in {"complete", "pending", "partial"}:
            raise ValueError("Unrecognized usage backfill status")
        metrics = {}
        for name, unit in METRIC_UNITS.items():
            if name not in raw["metrics"]:
                continue
            metric = raw["metrics"][name]
            if metric["unit"] != unit:
                raise ValueError(f"Unrecognized unit for {name}")
            usage = {key: metric["usage"][key] for key in ("current_day", "current_month")}
            if any(not valid_amount(value) for value in usage.values()):
                raise ValueError(f"Invalid usage for {name}")
            metrics[name] = {"unit": metric["unit"], "usage": usage}
        if "functionCalls" not in metrics or "databaseIoGb" not in metrics:
            raise ValueError("Required usage dimensions are missing")
    except (subprocess.SubprocessError, OSError, ValueError, KeyError, TypeError):
        raise ValueError("Could not capture validated usage; no output written. Check CLI access and response schema.") from None
    return command[0], seed_status, metrics


def sample_logs(executable, backend, args):
    log_command = [executable] + ["logs", "--deployment", args.deployment,
                                "--history", str(args.log_history), "--jsonl"]
    child = subprocess.Popen(log_command, cwd=backend, stdin=subprocess.DEVNULL,
                             stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    try:
        stdout, _ = child.communicate(timeout=args.log_sample_seconds)
    except subprocess.TimeoutExpired:
        child.terminate()
        try:
            stdout, _ = child.communicate(timeout=10)
        except subprocess.TimeoutExpired:
            child.kill()
            stdout, _ = child.communicate()
    if child.returncode not in (0, -15, -9):
        raise ValueError("Could not sample execution logs; no output written.")
    return stdout.splitlines()


def summarize_execution(lines, args, window):
    summaries = {}
    first = last = first_seen = last_seen = None
    rejected = 0
    for line in lines:
        if not line.strip():
            continue
        try:
            event = json.loads(line.decode("utf-8"))
        except (ValueError, RecursionError):
            rejected += 1
            continue
        if isinstance(event, dict) and event.get("kind") == "Progress":
            continue
        if not isinstance(event, dict) or event.get("kind") != "Completion":
            rejected += 1
            continue
        name = event.get("identifier")
        timestamp = event.get("timestamp")
        usage_stats = event.get("usageStats", {})
        if (not isinstance(name, str) or not name or type(timestamp) not in (int, float)
                or not 0 <= timestamp < 253_402_300_800 or not isinstance(usage_stats, dict)):
            rejected += 1
            continue
        if LAYERED_GET.fullmatch(name):
            name = "GET /content/layered/"
        elif name not in OBSERVED_FUNCTIONS:
            name = "other"
        first_seen = timestamp if first_seen is None else min(first_seen, timestamp)
        last_seen = timestamp if last_seen is None else max(last_seen, timestamp)
        if window and not window[0] <= timestamp < window[1]:
            continue
        is_measured_action = name != "other" and event.get("udfType") == "Action"
        execution = event.get("executionTime")
        memory = usage_stats.get("memoryUsedMb") if is_measured_action else None
        counters = {key: usage_stats.get(key) for key in LOG_COUNTERS}
        if (any(value is not None and not valid_amount(value) for value in (execution, memory))
                or any(value is not None and (type(value) is not int or not valid_amount(value))
                       for value in counters.values())):
            rejected += 1
            continue
        first = timestamp if first is None else min(first, timestamp)
        last = timestamp if last is None else max(last, timestamp)
        row = summaries.setdefault(name, dict.fromkeys(LOG_COUNTERS, 0) | {
            "completionEvents": 0, "cachedResultEvents": 0, "executionSeconds": 0, "failedEvents": 0,
            "actionMemoryGbHours": 0 if is_measured_action else None,
        })
        row["completionEvents"] += 1
        row["cachedResultEvents"] += event.get("cachedResult") is True
        row["failedEvents"] += bool(event.get("error"))
        if execution is None:
            row["executionSeconds"] = None
        elif row["executionSeconds"] is not None:
            row["executionSeconds"] += execution
        if is_measured_action:
            if memory is None or execution is None:
                row["actionMemoryGbHours"] = None
            elif row["actionMemoryGbHours"] is not None:
                row["actionMemoryGbHours"] += memory * execution / (1024 * 3600)
        for key, number in counters.items():
            if number is None:
                row[key] = None
            elif row[key] is not None:
                row[key] += number
    return {
        "scope": (
            "retained local execution logs; not billed usage" if args.local_log else
            "execution completions within requested UTC window; attribution needs workload evidence" if window else
            "ambient logs including requested history; not a controlled idle or native workload"
        ),
        "quality": {"partial": rejected > 0, "rejectedOrTruncatedRecords": rejected},
        "requestedWindow": {"sinceUtc": args.since, "untilUtc": args.until} if window else None,
        "historyReachesWindowStart": first_seen <= window[0] if window and first_seen is not None else None,
        "observedCompletionAtOrAfterWindowEnd": (
            last_seen >= window[1] if window and last_seen is not None else None
        ),
        "captureSeconds": None if args.local_log else args.log_sample_seconds,
        "requestedHistoryEvents": None if args.local_log else args.log_history,
        "firstEventUtc": datetime.fromtimestamp(first, timezone.utc).isoformat() if first is not None else None,
        "lastEventUtc": datetime.fromtimestamp(last, timezone.utc).isoformat() if last is not None else None,
        "functions": summaries,
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    source = parser.add_mutually_exclusive_group(required=True)
    source.add_argument("--deployment")
    source.add_argument("--local-log", type=Path, help="Retained local Convex completion JSONL; no CLI calls")
    parser.add_argument("--output", required=True, type=Path)
    parser.add_argument("--log-sample-seconds", type=int, default=0)
    parser.add_argument("--log-history", type=int, default=0)
    parser.add_argument("--since", help="Inclusive UTC execution-window start")
    parser.add_argument("--until", help="Exclusive UTC execution-window end")
    args = parser.parse_args()
    window = None
    if args.since or args.until:
        try:
            first = datetime.fromisoformat(args.since.replace("Z", "+00:00"))
            last = datetime.fromisoformat(args.until.replace("Z", "+00:00"))
            if first.utcoffset() is None or last.utcoffset() is None or first >= last or not (args.log_sample_seconds or args.local_log):
                raise ValueError()
            window = (first.timestamp(), last.timestamp())
        except (AttributeError, ValueError):
            parser.error("Execution window needs ordered timezone-aware --since/--until and logs")
    if args.local_log and (not window or args.log_sample_seconds or args.log_history):
        parser.error("--local-log needs --since/--until and cannot use live log flags")
    if args.local_log and (args.local_log.resolve() == args.output.resolve()
                           or args.local_log.exists() and args.output.exists()
                           and args.local_log.samefile(args.output)):
        parser.error("--local-log and --output must be different files")
    if not 0 <= args.log_sample_seconds <= 45 or not 0 <= args.log_history <= 2000:
        parser.error("Log sample must be 0-45 seconds and history 0-2000 events")
    started = datetime.now(timezone.utc).isoformat()
    seed_status = metrics = sample = None
    try:
        if args.local_log:
            with args.local_log.open("rb") as lines:
                sample = summarize_execution(lines, args, window)
        else:
            backend = Path(__file__).resolve().parents[1] / "backend"
            executable, seed_status, metrics = read_usage(backend, args)
            if args.log_sample_seconds:
                sample = summarize_execution(sample_logs(executable, backend, args), args, window)
    except (OSError, UnicodeError, ValueError) as error:
        parser.exit(1, f"Could not capture cost evidence: {error}\n")
    output = {
        "deployment": args.deployment,
        "scope": (
            "retained local execution logs; not billed usage" if args.local_log else
            "live deployment aggregate, not a reader journey or team allowance"
        ),
        "startedAtUtc": started,
        "completedAtUtc": datetime.now(timezone.utc).isoformat(),
        "seedStatus": seed_status,
        "metrics": metrics,
    }
    if sample is not None:
        output["sampledExecutionLogs"] = sample
    args.output.parent.mkdir(parents=True, exist_ok=True)
    data = json.dumps(output, indent=2, allow_nan=False) + "\n"
    with tempfile.NamedTemporaryFile(mode="w", encoding="utf-8", dir=args.output.parent, delete=False) as temporary:
        temporary_path = Path(temporary.name)
        try:
            temporary.write(data)
            temporary.close()
            temporary_path.replace(args.output)
        finally:
            temporary_path.unlink(missing_ok=True)
    if args.local_log:
        print("Summarized retained local execution logs; no hosted usage queried")
    else:
        print(f"Captured {len(metrics)} aggregate metrics; seedStatus={seed_status}")


if __name__ == "__main__":
    main()

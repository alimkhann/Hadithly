import argparse
import json
import os
from fcntl import LOCK_EX, LOCK_NB, flock
from functools import partial
from pathlib import Path
from time import time

from monitor_hadeethenc import (
    atomic_receipt,
    fetch_publisher_archive,
    graceful_termination,
    poll,
    release_pins,
)

REQUEST_SPACING = 900
DEFAULT_INTERVAL = 86400
ACTIONS = {
    "interrupted": "Check worker and disk before the next eligible run",
    "unavailable": "Keep current release and inspect the failure before retry",
    "review-required": "Inspect source diff and verify the exact snapshot before staging",
    "pinned": "Keep current release",
}


def publisher_deadline(root, prior):
    deadline = prior["nextRequestAt"] if prior is not None else 0
    for locale, pin in release_pins().items():
        path = root / locale / "observation.json"
        if path.parent.is_symlink() or path.is_symlink():
            raise ValueError("Invalid publisher observation path")
        if path.exists():
            observation = json.loads(path.read_bytes())
            if observation["url"] != pin["url"] or observation["locale"] != locale:
                raise ValueError("Publisher observation does not match pin")
            deadline = max(deadline, observation.get("retryAfter", 0))
    return deadline


def tick(root, pins, interval, *, fetch=fetch_publisher_archive, observed_at=None):
    descriptor = os.open(root, os.O_DIRECTORY | os.O_RDONLY | os.O_NOFOLLOW)
    try:
        try:
            flock(descriptor, LOCK_EX | LOCK_NB)
        except BlockingIOError:
            return {"status": "busy"}
        state = root / "schedule.json"
        if state.is_symlink():
            raise ValueError("Invalid scheduler receipt")
        prior = json.loads(state.read_bytes()) if state.exists() else None
        now = int(time()) if observed_at is None else observed_at
        deadline = publisher_deadline(root, prior)
        if deadline > now:
            return {"status": "not-due", "nextRequestAt": deadline}
        locales = sorted(pins)
        if prior and prior["locale"] in locales:
            offset = locales.index(prior["locale"]) + 1
            locales = locales[offset:] + locales[:offset]
        due = []
        for locale in locales:
            reservation = {"locale": locale, "observedAt": now, "status": "interrupted",
                           "action": ACTIONS["interrupted"], "nextRequestAt": now + REQUEST_SPACING}

            result = poll(locale, pins[locale], root, minimum_interval=interval, observed_at=observed_at,
                          fetch=fetch, before_fetch=partial(atomic_receipt, state, reservation))
            if result["status"] in {"not-due", "backoff"}:
                due.append(max(result.get("nextCheckAt", 0), result.get("retryAfter", 0)))
                continue
            summary = {key: result[key] for key in (
                "status", "locale", "observedAt", "pinSHA256", "sha256", "conditionalNotModified",
                "failures", "error", "retryAfter",
            ) if key in result}
            summary["action"] = ACTIONS[result["status"]]
            summary["nextRequestAt"] = max(now + REQUEST_SPACING, result.get("retryAfter", 0))
            atomic_receipt(state, summary)
            return summary
        return {"status": "not-due", "nextRequestAt": min(due)}
    finally:
        os.close(descriptor)


def main(argv=None, *, fetch=fetch_publisher_archive):
    pins = release_pins()
    parser = argparse.ArgumentParser(description="Run one due HadeethEnc check under an approved host timer")
    parser.add_argument("output", type=Path)
    parser.add_argument("--locale", action="append", required=True, choices=sorted(pins))
    parser.add_argument("--interval", type=int, default=DEFAULT_INTERVAL)
    parser.add_argument("--allow-publisher", action="store_true", required=True)
    args = parser.parse_args(argv)
    root = args.output.resolve()
    if args.interval < 3600 or any((parent / ".git").exists() for parent in (root, *root.parents)):
        parser.error("Use a private directory outside Git and an interval of at least 3600 seconds")
    try:
        root.mkdir(mode=0o700, parents=True, exist_ok=True)
        result = tick(root, {locale: pins[locale] for locale in args.locale}, args.interval, fetch=fetch)
    except (OSError, ValueError, TypeError, KeyError, AttributeError):
        result = {"status": "blocked", "action": "Check private storage, pins and receipts before resuming"}
    print(json.dumps(result))
    return int(result["status"] in {"blocked", "unavailable", "review-required"})


if __name__ == "__main__":
    with graceful_termination():
        raise SystemExit(main())

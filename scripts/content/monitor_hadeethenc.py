"""Check pinned HadeethEnc archives and retain changed bytes for review."""

import argparse
import json
import os
import re
import sqlite3
import tempfile
from email.utils import parsedate_to_datetime
from fcntl import LOCK_EX, flock
from hashlib import file_digest, sha256
from http.client import HTTPException
from pathlib import Path
from time import monotonic, time
from urllib.error import HTTPError, URLError
from urllib.parse import urlsplit
from urllib.request import HTTPRedirectHandler, Request, build_opener
from zipfile import ZIP_DEFLATED, ZIP_STORED, BadZipFile, ZipFile
from zlib import error as DecompressionError

from ingest import HERE, SCALE_CONFIG, HadeethEnc, encode

FETCH_SECONDS = 90
ARCHIVE_COMPRESSION = {ZIP_STORED, ZIP_DEFLATED}
# ZIP encryption, patched data and strong encryption flags.
UNSUPPORTED_ARCHIVE_FLAGS = (1 << 0) | (1 << 5) | (1 << 6)
COMMON_COLUMNS = {"id", "hadeeth", "title", "grade", "attribution", "explanation"}
EDITION_COLUMNS = {"ar": {"current", "reference", "version"}, "translation": {"ar_version", "hadeeth_ar"}}


class FixedPublisherOrigin(HTTPRedirectHandler):
    def redirect_request(self, *_args, **_kwargs):
        return None


def valid_url(url, locale):
    if not re.fullmatch(r"[a-z]{2,3}", locale):
        return False
    parsed = urlsplit(url)
    return (parsed.scheme, parsed.netloc, parsed.path, parsed.query, parsed.fragment) == (
        "https", "hadeethenc.com", f"/downloads/sqlite/{locale}.sqlite.zip", "", "",
    )


def atomic_receipt(path, receipt):
    with tempfile.NamedTemporaryFile(dir=path.parent, delete=False) as temp:
        temporary = Path(temp.name)
        try:
            temp.write(encode(receipt) + b"\n")
            temp.flush()
            temporary.replace(path)
        finally:
            temporary.unlink(missing_ok=True)


def checked_headers(response):
    return {
        name: value
        for name in ("ETag", "Last-Modified")
        if (value := response.headers.get(name)) and len(value) <= 512 and not re.search(r"[\x00-\x1f\x7f]", value)
    }


def retry_deadline(error, now):
    if not isinstance(error, HTTPError) or error.code not in (429, 503):
        return now
    header = (error.headers.get("Retry-After") or "").strip()
    if re.fullmatch(r"[0-9]{1,10}", header):
        return now + int(header)
    try:
        deadline = parsedate_to_datetime(header)
        return int(deadline.timestamp()) if deadline.tzinfo is not None else now
    except (ValueError, OverflowError, OSError):
        return now


def fetch_archive(opener, url, locale, directory, validators, limit):
    headers = {"Accept-Encoding": "identity"}
    if "ETag" in validators:
        headers["If-None-Match"] = validators["ETag"]
    if "Last-Modified" in validators:
        headers["If-Modified-Since"] = validators["Last-Modified"]
    deadline = monotonic() + FETCH_SECONDS
    try:
        response = opener.open(Request(url, headers=headers), timeout=25)
    except HTTPError as error:
        with error:
            if monotonic() >= deadline:
                raise TimeoutError("Publisher archive exceeded the fetch deadline") from error
            if error.code == 304 and validators and error.geturl() == url:
                return None, None
        raise
    with response:
        if response.geturl() != url or response.status != 200 or response.headers.get("Content-Encoding") not in (None, "identity"):
            raise ValueError("Publisher archive response did not match the pinned origin or encoding")
        total = 0
        digest = sha256()
        with tempfile.NamedTemporaryFile(dir=directory, delete=False) as temp:
            pending = Path(temp.name)
            try:
                while True:
                    if monotonic() >= deadline:
                        raise TimeoutError("Publisher archive exceeded the fetch deadline")
                    chunk = response.read1(64 * 1024)
                    if monotonic() >= deadline:
                        raise TimeoutError("Publisher archive exceeded the fetch deadline")
                    if not chunk:
                        break
                    total += len(chunk)
                    if total > limit:
                        raise ValueError("Archive exceeds monitored byte limit")
                    digest.update(chunk)
                    temp.write(chunk)
                temp.flush()
                with ZipFile(pending) as archive:
                    member = archive.getinfo(f"{locale}.sqlite")
                    if (member.flag_bits & UNSUPPORTED_ARCHIVE_FLAGS or member.compress_type not in ARCHIVE_COMPRESSION
                            or member.file_size < 16 or member.file_size > limit * 32):
                        raise ValueError("Unexpected SQLite archive member")
                receipt = {"sha256": digest.hexdigest(), "bytes": total, "validators": checked_headers(response)}
                records, _ = HadeethEnc.load(directory, locale, {**receipt, "file": pending.name})
                required = COMMON_COLUMNS | EDITION_COLUMNS["ar" if locale == "ar" else "translation"]
                if not records or not required.issubset(next(iter(records.values()))):
                    raise ValueError("Publisher archive is missing required edition columns or records")
                receipt["databaseVerified"] = True
                receipt["editionColumnsVerified"] = True
                candidate = directory / f"{receipt['sha256']}.sqlite.zip"
                try:
                    candidate.hardlink_to(pending)
                except FileExistsError:
                    if (candidate.is_symlink() or not candidate.is_file() or candidate.stat().st_size != total
                            or sha256(candidate.read_bytes()).hexdigest() != receipt["sha256"]):
                        raise ValueError("Existing immutable archive does not match its receipt")
                return receipt, candidate
            finally:
                pending.unlink(missing_ok=True)


def compare_revision(locale, baseline_directory, pin, candidate_path, candidate_receipt):
    previous, previous_categories = HadeethEnc.load(baseline_directory, locale, pin)
    current, current_categories = HadeethEnc.load(candidate_path.parent, locale, {
        **candidate_receipt, "file": candidate_path.name,
    })
    changed = []
    for number in sorted(previous.keys() & current.keys(), key=int):
        before, after = previous[number], current[number]
        fields = sorted(
            field for field in before.keys() | after.keys()
            if field not in before or field not in after or before[field] != after[field]
        )
        if previous_categories.get(number, []) != current_categories.get(number, []):
            fields.append("categoryMembership")
        if fields:
            changed.append({"number": number, "fields": fields})
    return {
        "previousCount": len(previous),
        "candidateCount": len(current),
        "added": sorted(current.keys() - previous.keys(), key=int),
        "removed": sorted(previous.keys() - current.keys(), key=int),
        "changed": changed,
    }


def poll(locale, pin, root, *, opener=None, observed_at=None, baseline_directory=None):
    if not valid_url(pin["url"], locale) or not re.fullmatch(r"[0-9a-f]{64}", pin["sha256"]):
        raise ValueError("Invalid trusted publisher pin")
    root = root.resolve(strict=True)
    directory = root / locale
    directory.mkdir(mode=0o700, exist_ok=True)
    if directory.is_symlink() or directory.resolve() != directory:
        raise ValueError("Publisher observations must stay inside the private output directory")
    descriptor = os.open(directory, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW)
    try:
        flock(descriptor, LOCK_EX)
        return poll_edition(locale, pin, directory, opener, observed_at, baseline_directory)
    finally:
        os.close(descriptor)


def poll_edition(locale, pin, directory, opener, observed_at, baseline_directory):
    state = directory / "observation.json"
    if state.is_symlink():
        raise ValueError("Publisher observations must stay inside the private output directory")
    previous = json.loads(state.read_bytes()) if state.exists() else {}
    if previous.get("url") != pin["url"] or previous.get("pinSHA256") != pin["sha256"]:
        previous = {}
    now = int(time() if observed_at is None else observed_at)
    if previous and previous.get("retryAfter", 0) > now:
        return {"locale": locale, "status": "backoff", "retryAfter": previous["retryAfter"]}
    archive_sha = previous.get("sha256")
    archive = directory / f"{archive_sha}.sqlite.zip"
    previous_valid = (
        previous.get("databaseVerified") is True
        and previous.get("editionColumnsVerified") is True
        and isinstance(archive_sha, str) and re.fullmatch(r"[0-9a-f]{64}", archive_sha) and archive.is_file()
        and not archive.is_symlink() and archive.stat().st_size == previous.get("bytes")
    )
    if previous_valid:
        with archive.open("rb") as archived:
            previous_valid = file_digest(archived, "sha256").hexdigest() == archive_sha
    request = opener or build_opener(FixedPublisherOrigin())
    limit = max(2 * pin["bytes"], 1024 * 1024)
    base = {"locale": locale, "url": pin["url"], "pinSHA256": pin["sha256"], "observedAt": now}
    try:
        receipt, candidate = fetch_archive(
            request, pin["url"], locale, directory, previous.get("validators", {}) if previous_valid else {}, limit,
        )
    except (URLError, TimeoutError, HTTPException, ValueError, BadZipFile, DecompressionError, KeyError, sqlite3.Error) as error:
        failures = previous.get("failures", 0) + 1
        result = {**previous, **base, "status": "unavailable", "failures": failures,
                  "retryAfter": max(now + 60 * 2 ** min(failures, 6), retry_deadline(error, now)),
                  "error": type(error).__name__}
        atomic_receipt(state, result)
        return result
    not_modified = receipt is None
    if not_modified:
        receipt = {
            key: previous[key] for key in ("sha256", "bytes", "validators", "databaseVerified", "editionColumnsVerified")
        }
        candidate = archive
    result = {**base, **receipt, "status": "pinned" if receipt["sha256"] == pin["sha256"] else "review-required",
              "conditionalNotModified": not_modified, "archive": candidate.name}
    if result["status"] == "review-required" and baseline_directory is not None:
        try:
            result["revisionDiff"] = compare_revision(locale, baseline_directory, pin, candidate, receipt)
        except (BadZipFile, KeyError, OSError, ValueError, sqlite3.Error) as error:
            result["revisionDiffError"] = type(error).__name__
    atomic_receipt(state, result)
    return result


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("output", type=Path, help="Private working directory for immutable archives and observations")
    parser.add_argument("--locale", action="append", help="One or more existing pinned exact locales")
    parser.add_argument("--baseline-dir", type=Path, help="Verified pinned archives for the source revision comparison")
    parser.add_argument("--inventory", type=Path, help="An approved schema 3 build inventory of usable exact locales")
    args = parser.parse_args()
    if args.inventory:
        inventory = json.loads(args.inventory.read_bytes())
        pins = {
            locale: inventory["sources"][locale]
            for locale, edition in inventory["editions"].items()
            if edition.get("manifest") and edition.get("passages", 0) > 0
        }
    else:
        core = json.loads((HERE / "hadeethenc-pilot.json").read_bytes())["sources"]
        extra = json.loads(SCALE_CONFIG.read_bytes())["additionalSources"]
        pins = {**core, **extra}
    locales = list(dict.fromkeys(args.locale or pins))
    if any(locale not in pins for locale in locales):
        parser.error("Every locale must select an existing release pin")
    output = args.output.resolve()
    if any((parent / ".git").exists() for parent in (output, *output.parents)):
        parser.error("Choose an output path outside all Git worktrees")
    output.mkdir(mode=0o700, parents=True, exist_ok=True)
    for locale in locales:
        result = poll(locale, pins[locale], output, baseline_directory=args.baseline_dir)
        print(json.dumps(result, ensure_ascii=False), flush=True)


if __name__ == "__main__":
    main()

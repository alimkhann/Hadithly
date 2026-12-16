"""Capture selected Sunnah.com v1 collections to a new private local directory."""

import argparse
import os
import re
import sys
from datetime import datetime, timezone
from pathlib import Path
from time import monotonic, sleep
from urllib.error import HTTPError, URLError
from urllib.parse import urlencode
from urllib.request import HTTPRedirectHandler, ProxyHandler, Request, build_opener

from ingest import digest, encode
from ingest_layered import load_json, private_output, require
from ingest_sunnah_com import (
    allow_fields,
    book_evidence,
    checked_books,
    inspect_record,
    localized,
    valid_pagination,
)

ORIGIN = "https://api.sunnah.com"
LIMIT = 100
TIMEOUT = 20
MAX_RESPONSE_BYTES = 8 * 1024 * 1024
DEFAULT_TOTAL_BYTES = 128 * 1024 * 1024
HARD_TOTAL_BYTES = 256 * 1024 * 1024
SLUG = re.compile(r"[a-z0-9][a-z0-9-]{0,30}")
BOOK = re.compile(r"[a-zA-Z0-9-]{1,32}")


class NoRedirect(HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        return None


def transport(opener, key, url, max_bytes):
    request = Request(url, headers={"X-API-Key": key, "Accept": "application/json"})
    try:
        with opener.open(request, timeout=TIMEOUT) as response:
            content = response.read(max_bytes + 1)
    except HTTPError as error:
        error.close()
        raise ValueError(f"Sunnah.com refused the request (HTTP {error.code}); capture stopped") from None
    except (URLError, OSError):
        raise ValueError("Sunnah.com request failed; capture stopped") from None
    require(len(content) <= max_bytes, "Response exceeds the byte budget")
    return content


def capture_book(book):
    return book_evidence(book, localized(book["book"]))


def capture_hadith(row):
    languages = []
    for item in localized(row["hadith"]).values():
        grades = item.get("grades", [])
        require(isinstance(grades, list) and all(isinstance(grade, dict) for grade in grades),
                "Malformed grade data")
        languages.append({
            **allow_fields(item, lang=(str,), chapterNumber=(int, str), chapterTitle=(str,), urn=(int,), body=(str,)),
            "grades": [allow_fields(grade, graded_by=(str,), grade=(str,)) for grade in grades],
        })
    return {
        **allow_fields(row, collection=(str,), bookNumber=(str,), chapterId=(str,), hadithNumber=(str,)),
        "hadith": languages,
    }


def private_write(path, data):
    descriptor = os.open(path, os.O_EXCL | os.O_CREAT | os.O_WRONLY, 0o600)
    with os.fdopen(descriptor, "wb") as file:
        file.write(data)


def capture(output, collections, max_pages, max_records, key, *, max_bytes=DEFAULT_TOTAL_BYTES,
            opener=None, clock=monotonic, pause=sleep, collection_scan=False, page_size=LIMIT):
    require(collections and len(set(collections)) == len(collections)
            and all(SLUG.fullmatch(name) for name in collections), "Choose distinct collection slugs")
    require(type(page_size) is int and 1 <= page_size <= LIMIT, "Invalid requested page size")
    require(not collection_scan or len(collections) == 1, "Choose one collection for a collection scan")
    require(0 < max_pages <= 1000 and 0 < max_records <= 100_000, "Invalid request or record budget")
    require(isinstance(key, str) and re.fullmatch(r"[!-~]{1,512}", key),
            "Set SUNNAH_COM_API_KEY in the environment")
    require(type(max_bytes) is int and 0 < max_bytes <= HARD_TOTAL_BYTES, "Invalid cumulative response byte budget")
    opener = opener if opener is not None else build_opener(ProxyHandler({}), NoRedirect())
    requests, records, raw_bytes, last_request = 0, 0, 0, None

    def save(path, value):
        data = encode(value)
        require(encode(key)[1:-1] not in data, "Credential appeared in retained response data")
        private_write(path, data)
        return digest(data)

    def pages(path, serialize, evidence, *, hadith, collection_filter=None):
        nonlocal requests, records, raw_bytes, last_request
        total, limit, index, received = None, None, 1, 0
        while True:
            require(requests < max_pages, "Request budget exhausted; capture stopped")
            remaining = max_bytes - raw_bytes
            require(remaining > 0, "Cumulative response byte budget exhausted; capture stopped")
            if last_request is not None:
                pause(max(0, 1 - (clock() - last_request)))
            last_request = clock()
            requests += 1
            query = {"page": index, "limit": page_size}
            if collection_filter:
                query["collection"] = collection_filter
            url = f"{ORIGIN}{path}?{urlencode(query)}"
            scope = f"{path}{' for ' + collection_filter if collection_filter else ''} page {index}"
            raw = transport(opener, key, url, min(remaining, MAX_RESPONSE_BYTES))
            raw_bytes += len(raw)
            try:
                page = load_json(raw)
            except ValueError:
                raise ValueError("Invalid Sunnah.com JSON; capture stopped") from None
            require(valid_pagination(page), f"Invalid response pagination at {scope}")
            if total is None:
                total, limit = page["total"], page["limit"]
                require(total >= 0 and 1 <= limit <= LIMIT,
                        "Invalid response pagination")
                remaining_pages = max(1, (total + limit - 1) // limit) - 1
                require(requests + remaining_pages <= max_pages, "Response exceeds remaining request budget")
                if hadith:
                    require(records + total <= max_records, "Response exceeds remaining record budget")
            more = received + limit < total
            previous, next_page = (index - 1 or None), (index + 1 if more else None)
            require(page["total"] == total and page["limit"] == limit and page["previous"] == previous
                    and page["next"] == next_page and isinstance(page["data"], list)
                    and len(page["data"]) == min(limit, total - received), f"Incomplete response page chain at {scope}")
            safe = {"data": [serialize(item) for item in page["data"]], "total": total, "limit": limit,
                    "previous": previous, "next": next_page}
            evidence.append({"url": url, "rawResponseSHA256": digest(raw), "retainedPageSHA256": digest(encode(safe)),
                             "rawBytes": len(raw)})
            received += len(safe["data"])
            if hadith:
                records += len(safe["data"])
            yield safe
            if not more:
                return
            index += 1

    result = {"source": ORIGIN, "collections": {}, "startedUTC": datetime.now(timezone.utc).isoformat()}
    with private_output(output) as directory:
        for slug in collections:
            evidence = []
            base = f"/v1/collections/{slug}/books"
            if collection_scan:
                scan = list(pages("/v1/hadiths", capture_hadith, evidence, hadith=True, collection_filter=slug))
                payload = {"collection": slug, "collectionPages": scan}
            else:
                catalogue = list(pages(base, capture_book, evidence, hadith=False))
                books = [book for page in catalogue for book in page["data"]]
                require(bool(books), "Collection has no books")
                payload = {"collection": slug, "books": books, "pages": []}
                seen = set()
                for book in books:
                    number = book["bookNumber"]
                    require(isinstance(number, str) and BOOK.fullmatch(number) and number not in seen,
                            "Invalid or repeated book identifier")
                    seen.add(number)
                    payload["pages"].extend(pages(f"{base}/{number}/hadiths", capture_hadith, evidence, hadith=True))
            # Check the same book/page membership the offline importer requires.
            source_urns, book_count = set(), 0
            for _, rows in checked_books(payload):
                book_count += 1
                for row in rows:
                    inspect_record(row, source_urns)
            snapshot = save(directory / f"{slug}.json", payload)
            book_source = ({"bookMetadataSource": "passage-groups"} if collection_scan else
                           {"catalogueSHA256": save(directory / f"{slug}-catalogue-pages.json", catalogue)})
            result["collections"][slug] = {"snapshotSHA256": snapshot, **book_source,
                                           "pages": evidence, "books": book_count}
        result.update(requests=requests, records=records, rawResponseBytes=raw_bytes)
        save(directory / "capture-receipt.json", result)
    return result


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("output", type=Path)
    parser.add_argument("--collection", action="append", required=True)
    parser.add_argument("--max-pages", required=True, type=int)
    parser.add_argument("--max-records", required=True, type=int)
    parser.add_argument("--max-bytes", type=int, default=DEFAULT_TOTAL_BYTES)
    parser.add_argument("--collection-scan", action="store_true")
    parser.add_argument("--page-size", type=int, default=LIMIT)
    args = parser.parse_args()
    try:
        result = capture(args.output, args.collection, args.max_pages, args.max_records,
                         os.environ.get("SUNNAH_COM_API_KEY"), max_bytes=args.max_bytes,
                         collection_scan=args.collection_scan, page_size=args.page_size)
    except ValueError as error:
        message = str(error)
        key = os.environ.get("SUNNAH_COM_API_KEY")
        print(message.replace(key, "[redacted]") if key else message, file=sys.stderr)
        return 1
    except (KeyError, TypeError, OSError):
        print("Could not capture Sunnah.com response; check response schema or output location", file=sys.stderr)
        return 1
    print(f"Saved {result['records']} hadith records from {result['requests']} requests.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

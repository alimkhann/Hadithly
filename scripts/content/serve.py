"""Serve only generated immutable artifacts on a loopback development origin."""

import argparse
import re
from http import HTTPStatus
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

OBJECT = re.compile(r"/(chunk|index|pack)-([0-9a-f]{64})\.json")
SAVED_REFERENCE = re.compile(r"/(references)-([0-9a-f]{64})\.json")
RANGE = re.compile(r"bytes=([0-9]+)-")


def serve(root, port, *, saved_references=False):
    allowed = SAVED_REFERENCE if saved_references else OBJECT

    class Handler(BaseHTTPRequestHandler):
        def do_GET(self):
            self.send_object(include_body=True)

        def do_HEAD(self):
            self.send_object(include_body=False)

        def send_object(self, include_body):
            match = allowed.fullmatch(self.path)
            path = root / self.path[1:]
            if match is None or not path.is_file():
                self.send_error(HTTPStatus.NOT_FOUND)
                return
            kind, checksum = match.groups()
            etag = f'"{checksum}"'
            if self.headers.get("If-None-Match") == etag:
                self.send_response(HTTPStatus.NOT_MODIFIED)
                self.send_cache_headers(etag)
                self.end_headers()
                return
            size = path.stat().st_size
            requested = self.headers.get("Range")
            range_start = None
            if kind == "pack" and requested and self.headers.get("If-Range", etag) == etag:
                byte_range = RANGE.fullmatch(requested)
                if byte_range is None or len(byte_range.group(1)) > 12 or int(byte_range.group(1)) >= size:
                    self.send_response(HTTPStatus.REQUESTED_RANGE_NOT_SATISFIABLE)
                    self.send_header("Content-Range", f"bytes */{size}")
                    self.end_headers()
                    return
                range_start = int(byte_range.group(1))
            self.send_response(HTTPStatus.OK if range_start is None else HTTPStatus.PARTIAL_CONTENT)
            self.send_header("Content-Type", "application/json")
            self.send_cache_headers(etag)
            if kind == "pack":
                self.send_header("Accept-Ranges", "bytes")
            else:
                self.send_header("Content-Encoding", "gzip")
            if range_start is not None:
                self.send_header("Content-Range", f"bytes {range_start}-{size - 1}/{size}")
            self.send_header("Content-Length", str(size - (range_start or 0)))
            self.end_headers()
            if include_body:
                with path.open("rb") as stream:
                    if range_start is not None:
                        stream.seek(range_start)
                    while data := stream.read(128 * 1024):
                        self.wfile.write(data)

        def send_cache_headers(self, etag):
            policy = "private, no-store" if saved_references else "public, max-age=31536000, immutable"
            self.send_header("Cache-Control", policy)
            self.send_header("ETag", etag)

    ThreadingHTTPServer(("127.0.0.1", port), Handler).serve_forever()


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("root", type=Path)
    parser.add_argument("--port", type=int)
    parser.add_argument("--saved-references", action="store_true")
    options = parser.parse_args()
    port = options.port if options.port is not None else (8746 if options.saved_references else 8745)
    serve(options.root, port, saved_references=options.saved_references)

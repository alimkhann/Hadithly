"""Serve only generated immutable artifacts on a loopback development origin."""

import argparse
import re
from http import HTTPStatus
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

OBJECT = re.compile(r"/(chunk|pack)-([0-9a-f]{64})\.json")


def serve(root, port):
    class Handler(BaseHTTPRequestHandler):
        def do_GET(self):
            match = OBJECT.fullmatch(self.path)
            if match is None:
                self.send_error(HTTPStatus.NOT_FOUND)
                return
            path = root / self.path[1:]
            if not path.is_file():
                self.send_error(HTTPStatus.NOT_FOUND)
                return
            kind, checksum = match.groups()
            etag = f'"{checksum}"'
            if self.headers.get("If-None-Match") == etag:
                self.send_response(HTTPStatus.NOT_MODIFIED)
                self.send_header("ETag", etag)
                self.send_header("Cache-Control", "public, max-age=31536000, immutable")
                self.end_headers()
                return
            body = path.read_bytes()
            self.send_response(HTTPStatus.OK)
            self.send_header("Content-Type", "application/json")
            self.send_header("Cache-Control", "public, max-age=31536000, immutable")
            self.send_header("ETag", etag)
            self.send_header("Content-Length", str(len(body)))
            if kind == "chunk":
                self.send_header("Content-Encoding", "gzip")
            self.end_headers()
            self.wfile.write(body)

    ThreadingHTTPServer(("127.0.0.1", port), Handler).serve_forever()


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("root", type=Path)
    parser.add_argument("--port", type=int, default=8745)
    options = parser.parse_args()
    serve(options.root, options.port)

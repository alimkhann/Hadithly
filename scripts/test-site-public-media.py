#!/usr/bin/env python3
"""Exercise website media failover with a real HTTP response body that stalls."""

import argparse
import json
import threading
import time
from collections import Counter
from contextlib import contextmanager
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import urlsplit

from playwright.sync_api import sync_playwright

ROOT = Path(__file__).resolve().parents[1]
ASSET = "/assets/audio/test.m4a"
CDN = "https://assets.hadithly.app"
MODE = ("stall", "progress", "drip", "local-deadline", "model-deadline", "slow-link", "cancel-cdn", "cancel-local", "navigate")
PAGE = """
<!doctype html><meta name="hadithly-public-media" content="r2-v1">
<script type="module">
import { readPublicAsset } from '/public-media.js';
const scenario=new URLSearchParams(location.search).get('scenario');
const controller=new AbortController();
const start=performance.now();
const stop=()=>controller.abort();
if(scenario==='slow-link')Object.defineProperty(navigator,'connection',{value:{downlink:1.75}});
addEventListener('pagehide',stop,{once:true});
if(scenario==='cancel-cdn')setTimeout(stop,600);
if(scenario==='cancel-local')setTimeout(stop,3900);
try {
  const body=await readPublicAsset('/assets/audio/test.m4a?scenario='+scenario,r=>r.text(),{signal:controller.signal,timeoutMs:['progress','model-deadline'].includes(scenario)?10000:8000});
  window.result={body,elapsed:performance.now()-start};
} catch(error) {
  window.result={error:error.name,elapsed:performance.now()-start};
}
</script>
"""


@contextmanager
def listen(handler):
    server = ThreadingHTTPServer(("127.0.0.1", 0), handler)
    thread = threading.Thread(target=server.serve_forever, daemon=True)
    thread.start()
    try:
        yield f"http://127.0.0.1:{server.server_port}"
    finally:
        server.shutdown()
        server.server_close()


def make_handler(side, counts, source=""):
    class Handler(BaseHTTPRequestHandler):
        def log_message(self, *_args):
            pass

        def do_GET(self):  # noqa: N802
            request = urlsplit(self.path)
            if request.path == "/public-media.js":
                return self.body(source.encode(), "text/javascript")
            if request.path == "/public-media-index.js":
                index = {ASSET: "a" * 64}
                return self.body(("export const publicAssetHashes=" + json.dumps(index)).encode(), "text/javascript")
            if request.path == "/landed":
                return self.body(b"landed", "text/plain")
            if request.path == "/":
                return self.body(PAGE.encode(), "text/html")
            if not request.path.endswith(ASSET):
                self.send_error(404)
                return
            scenario = request.query.removeprefix("scenario=")
            counts[scenario, side] += 1
            if side == "local" and scenario not in ("cancel-local", "local-deadline", "model-deadline"):
                return self.body(b"local", "audio/mp4")
            if side == "cdn" and scenario == "progress":
                return self.body(b"cdn-progress", "audio/mp4", progress=True)
            return self.body(b"partial stream", "audio/mp4", stall=True, drip=scenario in ("drip", "local-deadline", "model-deadline"))

        def body(self, data, content_type, progress=False, stall=False, drip=False):
            self.send_response(200)
            self.send_header("Content-Type", content_type)
            self.send_header("Content-Length", str(len(data)))
            self.send_header("Access-Control-Allow-Origin", "*")
            self.end_headers()
            try:
                if stall:
                    for offset in range(5 if drip else 1):
                        self.wfile.write(data[offset:offset + 1])
                        self.wfile.flush()
                        time.sleep(2.1 if drip else 9)
                elif progress:
                    for offset in (0, 3, 6, 9):
                        self.wfile.write(data[offset:offset + 3])
                        self.wfile.flush()
                        if offset < 9:
                            time.sleep(1.2)
                else:
                    self.wfile.write(data)
            except (BrokenPipeError, ConnectionResetError):
                pass

    return Handler


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--engine", choices=("chromium", "webkit"), default="chromium")
    parser.add_argument("--case", choices=MODE)
    args = parser.parse_args()
    counts = Counter()
    with listen(make_handler("cdn", counts)) as cdn:
        source = (ROOT / "site/public-media.js").read_text().replace(CDN, cdn)
        with listen(make_handler("local", counts, source)) as site, sync_playwright() as playwright:
            browser = getattr(playwright, args.engine).launch()
            for scenario in (args.case,) if args.case else MODE:
                page = browser.new_page()
                page.route(cdn + "/**", lambda route: route.continue_(url=route.request.url + "?scenario=" + scenario))
                page.goto(site + "/?scenario=" + scenario)
                if scenario == "navigate":
                    pending = time.monotonic() + 2
                    while not counts[scenario, "cdn"] and time.monotonic() < pending:
                        page.wait_for_timeout(30)
                    assert counts[scenario, "cdn"] == 1
                    page.goto(site + "/landed")
                    page.wait_for_timeout(3600)
                    assert not counts[scenario, "local"]
                    print(args.engine, scenario, "R2 canceled without Vercel retry", flush=True)
                else:
                    page.wait_for_function("window.result", timeout=11000)
                    result = page.evaluate("window.result")
                    count = counts[scenario, "local"]
                    print(args.engine, scenario, result, "local requests:", count, flush=True)
                    if scenario == "stall":
                        assert result.get("body") == "local" and 2800 <= result["elapsed"] < 7800 and count == 1
                    elif scenario == "progress":
                        assert result.get("body") == "cdn-progress" and result["elapsed"] > 3200 and count == 0
                    elif scenario == "drip":
                        assert result.get("body") == "local" and 2800 <= result["elapsed"] < 5000 and count == 1
                    elif scenario in ("local-deadline", "model-deadline"):
                        deadline = 10000 if scenario == "model-deadline" else 8000
                        assert result.get("error") in ("AbortError", "TimeoutError")
                        assert deadline - 400 <= result["elapsed"] < deadline + 1000 and count == 1
                    elif scenario == "slow-link":
                        assert result.get("body") == "local" and count == 1 and not counts[scenario, "cdn"]
                    else:
                        assert result.get("error") == "AbortError" and result["elapsed"] < 5500
                        assert count == (1 if scenario == "cancel-local" else 0)
                page.close()
            browser.close()


if __name__ == "__main__":
    main()

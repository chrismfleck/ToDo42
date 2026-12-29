#!/usr/bin/env python3
"""Local static server that rewrites /@* and /save* to index.html (Cloudflare Pages _redirects)."""
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
import os
import sys

ROOT = os.path.dirname(os.path.abspath(__file__))


class Handler(SimpleHTTPRequestHandler):
    def __init__(self, *args, **kwargs):
        super().__init__(*args, directory=ROOT, **kwargs)

    def guess_type(self, path):
        if path.endswith("apple-app-site-association") or path.endswith("/apple-app-site-association"):
            return "application/json"
        return super().guess_type(path)

    def do_GET(self):
        raw = self.path
        path = raw.split("?", 1)[0]
        query = raw[len(path) :]
        if path.startswith("/@") or path == "/save" or path.startswith("/save/") or path.startswith("/save?"):
            self.path = "/index.html" + query
        return super().do_GET()


def bind_server(start_port):
    port = start_port
    last_error = None
    for _ in range(20):
        try:
            return ThreadingHTTPServer(("127.0.0.1", port), Handler), port
        except OSError as error:
            last_error = error
            port += 1
    raise OSError(f"No free port in {start_port}–{start_port + 19}: {last_error}") from last_error


def main():
    start = int(sys.argv[1]) if len(sys.argv) > 1 else 4173
    server, port = bind_server(start)
    if port != start:
        print(f"port {start} busy, using {port}", file=sys.stderr)
    print(f"http://127.0.0.1:{port}/")
    print(f"http://127.0.0.1:{port}/@preview")
    print(f"http://127.0.0.1:{port}/save?handle=preview&item=demo-1")
    server.serve_forever()


if __name__ == "__main__":
    main()

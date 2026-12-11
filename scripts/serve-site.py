"""Serve the Railpaper landing page and collect suggestion tickets."""
import argparse
import html
import json
import os
from functools import partial
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
import sqlite3
from urllib.parse import urlsplit

ROOT = Path(__file__).resolve().parents[1]
SITE = ROOT / "site"
# The live ride on the page is the real engine. Locally it is served from the
# repo (src/ as /engine/, assets/ as /art/); a static host copies src/ to
# site/engine/ and takes the art from jsDelivr instead.
MOUNTS = {"/engine/": ROOT / "src", "/art/": ROOT / "assets"}


class SiteHandler(SimpleHTTPRequestHandler):
    def list_directory(self, path):
        self.send_error(404)

    def translate_path(self, path):
        clean = urlsplit(path).path
        for prefix, base in MOUNTS.items():
            if clean.startswith(prefix):
                target = (base / clean[len(prefix):]).resolve()
                if base.resolve() in target.parents:
                    return str(target)
                return str(base / "__missing__")
        return super().translate_path(path)

    def end_headers(self):
        if urlsplit(self.path).path.startswith("/art/"):
            self.send_header("Cache-Control", "public, max-age=86400")
        super().end_headers()

    def send_head(self):
        if urlsplit(self.path).path in ("/", "/index.html"):
            tags = '<meta name="railpaper-server" content="1">'
            download_url = os.environ.get("RAILPAPER_DOWNLOAD_URL")
            if download_url:
                tags += '<meta name="railpaper-download" content="{}">'.format(
                    html.escape(download_url, quote=True))
            page = (SITE / "index.html").read_text().replace("</head>", tags + "</head>").encode()
            self.send_response(200)
            self.send_header("Content-Type", "text/html; charset=utf-8")
            self.send_header("Content-Length", str(len(page)))
            self.end_headers()
            if self.command != "HEAD":
                self.wfile.write(page)
            return None
        return super().send_head()

    def do_POST(self):
        if urlsplit(self.path).path != "/api/requests":
            self.send_error(404)
            return
        if self.headers.get_content_type() != "application/json":
            self.send_error(415)
            return
        try:
            size = int(self.headers.get("Content-Length", "0"))
            if not 0 < size <= 8192:
                self.send_error(413)
                return
            data = json.loads(self.rfile.read(size))
            kind = data["kind"]
            idea = data["idea"].strip()
            name = str(data.get("name") or "").strip()
            if kind not in ("Destination", "Feature") or not 0 < len(idea) <= 1200 or len(name) > 80:
                raise ValueError()
        except (ValueError, TypeError, KeyError, AttributeError):
            self.send_error(400)
            return
        try:
            with sqlite3.connect(self.server.db_path) as db:
                ticket = db.execute("INSERT INTO suggestions(kind, idea, name) VALUES (?, ?, ?)", (kind, idea, name)).lastrowid
        except sqlite3.Error:
            self.send_error(503)
            return
        body = json.dumps({"id": ticket}).encode()
        self.send_response(201)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--port", type=int, default=4173)
    parser.add_argument("--host", default="127.0.0.1")
    args = parser.parse_args()
    db_path = Path(os.environ.get("RAILPAPER_REQUEST_DB", ROOT / "build" / "site" / "tickets.sqlite3"))
    db_path.parent.mkdir(parents=True, exist_ok=True)
    with sqlite3.connect(db_path) as db:
        db.execute("""CREATE TABLE IF NOT EXISTS suggestions (
            id INTEGER PRIMARY KEY, kind TEXT NOT NULL, idea TEXT NOT NULL,
            created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP)""")
        # tickets carry the passenger's name (optional) since the ticket form
        if "name" not in [row[1] for row in db.execute("PRAGMA table_info(suggestions)")]:
            db.execute("ALTER TABLE suggestions ADD COLUMN name TEXT NOT NULL DEFAULT ''")
    server = ThreadingHTTPServer((args.host, args.port), partial(SiteHandler, directory=SITE))
    server.db_path = db_path
    print(f"Railpaper website at http://{args.host}:{args.port}", flush=True)
    server.serve_forever()

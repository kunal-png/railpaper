# Serves this folder on 127.0.0.1:5173 with caching off, so the wallpaper
# (WebKit) always runs the current code and art.
import http.server, functools, sys

class NoCache(http.server.SimpleHTTPRequestHandler):
    def end_headers(self):
        self.send_header('Cache-Control', 'no-store')
        super().end_headers()
    def log_message(self, *a): pass

root = sys.argv[1] if len(sys.argv) > 1 else '.'
http.server.ThreadingHTTPServer(('127.0.0.1', 5173), functools.partial(NoCache, directory=root)).serve_forever()

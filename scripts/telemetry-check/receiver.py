#!/usr/bin/env python3
"""receiver.py <folder> : takes the place of the crash service in a test, and keeps each report as it arrived.

So a test shows exactly what the app would send, and no address of a real service is needed for it."""
import gzip
import http.server
import itertools
import os
import sys

folder, number = sys.argv[1], itertools.count(1)
os.makedirs(folder, exist_ok=True)


class Receiver(http.server.BaseHTTPRequestHandler):
    def do_POST(self):
        data = self.rfile.read(int(self.headers.get("Content-Length") or 0))
        if self.headers.get("Content-Encoding") == "gzip":
            data = gzip.decompress(data)
        with open(f"{folder}/{next(number):03}.envelope", "wb") as f:
            f.write(data)
        self.send_response(200)
        self.send_header("Content-Length", "2")
        self.end_headers()
        self.wfile.write(b"{}")

    def log_message(self, *args):
        pass


http.server.ThreadingHTTPServer(("127.0.0.1", 9009), Receiver).serve_forever()

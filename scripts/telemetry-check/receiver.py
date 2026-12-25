#!/usr/bin/env python3
"""receiver.py <folder> : takes the place of the crash service in a test, and keeps each report as it arrived.
receiver.py --check <folder> : prints what arrived, and fails if a private word is in it or if something is missing.

So a test shows exactly what the app would send, and no address of a real service is needed for it. The names and fields
are written here once more on purpose: the app's own list can not prove itself."""
import gzip
import http.server
import itertools
import json
import os
import re
import sys

PRIVATE = re.compile(rb"anna|homework|diary|example\.com|courses?.{1,3}4711|abcdefgh1234", re.I)
HAND_IN = {"kind", "size", "step", "code", "reason", "source", "screen", "method", "request", "status"}
LINES = {
    "app.start": {"version"}, "login.done": set(), "login.failed": HAND_IN - {"kind", "size"}, "screen.open": {"screen"},
    "http.failed": {"method", "request", "status"}, "handin.started": {"kind", "size"}, "handin.done": {"kind", "size"},
    "handin.failed": HAND_IN, "recording.stopped": {"seconds"}, "push.registered": set(), "push.opened": {"kind"},
}
NUMBERS = {
    "screen.open": {"screen"}, "http.duration": {"method", "request", "status"}, "http.failed": {"method", "request", "status"},
    "memory.footprint": {"screen"}, "handin.duration": {"kind", "size"}, "handin.failed": HAND_IN, "recording.seconds": set(),
}
# The package adds these: the build, the kind of phone and the random number of the installation.
PACKAGE = re.compile(r"sentry\.(sdk\.(name|version)|environment|release)|os\.(name|version)|device\.(brand|model|family)|user\.id")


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


def parts(data):
    """An envelope is a line about itself, and then for each part one line with its kind and length, and the part."""
    at = data.index(b"\n") + 1
    while at < len(data):
        end = data.find(b"\n", at)
        if end < 0:
            break
        head, at = json.loads(data[at:end] or b"{}"), end + 1
        size = head.get("length")
        if size is None:
            size = (data.find(b"\n", at) if b"\n" in data[at:] else len(data)) - at
        yield head.get("type"), data[at:at + size]
        at += size + 1


def check(folder):
    faults, errors, crashes, kinds = [], [], 0, {}
    found = {"log": {}, "trace_metric": {}}
    for name in sorted(os.listdir(folder)):
        with open(f"{folder}/{name}", "rb") as f:
            data = f.read()
        for word in {m.group().decode() for m in PRIVATE.finditer(data)}:
            faults.append(f"{name} holds the private text {word!r}")
        for kind, part in parts(data):
            kinds[kind] = kinds.get(kind, 0) + 1
            if kind == "event":
                event = json.loads(part)
                crashes += b'"handled":false' in part
                title = event.get("message") or {}
                title = title.get("formatted") if isinstance(title, dict) else title
                errors.append((title, event.get("fingerprint"), event.get("tags")))
            elif kind in found:
                for item in json.loads(part)["items"]:
                    title = item["body"] if kind == "log" else item["name"]
                    fields = {key: value["value"] for key, value in item["attributes"].items()}
                    own = {key: value for key, value in fields.items() if not PACKAGE.fullmatch(key)}
                    found[kind].setdefault(title, []).append((own, fields, item.get("value")))
            elif kind == "profile_chunk":
                chunk = json.loads(part)
                profile = chunk["profile"]
                functions = sorted({frame.get("function") or "?" for frame in profile["frames"]})
                print("PROFILE", json.dumps({"parts": sorted(chunk), "frame": sorted(profile["frames"][0]), "functions": len(functions),
                                            "some": functions[:6], "threads": profile["thread_metadata"],
                                            "numbers": sorted(chunk.get("measurements") or {}),
                                            "programs": sorted({os.path.basename(image.get("code_file") or "") for image in chunk["debug_meta"]["images"]})[:6]})[:3000])
            elif kind and "replay" in kind:
                faults.append(f"{name} holds a recording of the screen")

    print("WHAT ARRIVED:", ", ".join(f"{count} x {kind}" for kind, count in sorted(kinds.items(), key=str)))
    for title, fingerprint, tags in errors:
        print("ERROR", json.dumps([title, fingerprint, tags]))
    for kind, allowed, word in [("log", LINES, "LINE"), ("trace_metric", NUMBERS, "NUMBER")]:
        for title, items in sorted(found[kind].items()):
            for own, _, value in items:
                print(word, title, "" if value is None else value, json.dumps(own, sort_keys=True))
                if title not in allowed or not set(own) <= allowed[title] | {"role"}:
                    faults.append(f"{word} {title} is not on the list, or has a field too much")
        faults += [f"{word} {title} did not arrive" for title in allowed if title not in found[kind]]
        faults += [f"{word} {title} lost all its fields" for title in allowed
                   if allowed[title] and not any(own for own, _, _ in found[kind].get(title, []))]
        if found[kind]:
            print(f"ALL FIELDS OF ONE {word}", json.dumps(next(iter(found[kind].values()))[0][1], sort_keys=True))

    hand_ins = [fingerprint for title, fingerprint, _ in errors if title == "handin.failed recording, media service: HTTP 404"]
    if len(hand_ins) != 5 or any(one != hand_ins[0] for one in hand_ins):
        faults.append(f"five tries to hand in must be five reports of one fault, but there are {len(hand_ins)}")
    if not any((title or "").startswith("alert.shown") for title, _, _ in errors):
        faults.append("the error that a person sees did not arrive")
    if not any(title == "Telemetry test" for title, _, _ in errors):
        faults.append("the handled error did not arrive")
    if not crashes:
        faults.append("the crash did not arrive")
    if not any("profile" in (kind or "") for kind in kinds):
        faults.append("no profile arrived")
    for fault in faults:
        print("::error::" + fault)
    sys.exit(bool(faults))


if sys.argv[1] == "--check":
    check(sys.argv[2])
folder, number = sys.argv[1], itertools.count(1)
os.makedirs(folder, exist_ok=True)
http.server.ThreadingHTTPServer(("127.0.0.1", 9009), Receiver).serve_forever()

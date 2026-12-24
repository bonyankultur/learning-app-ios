#!/usr/bin/env python3
"""check-independence.py <app folder, .ipa or .zip> : finds every link to Instructure or to a tracking service in a built app.

The upstream app belongs to Instructure and talks to its services. This copy must not. Run this on each build, so that
an update from upstream cannot bring a link back. An address that may stay is listed below with its reason.
"""
import os
import plistlib
import re
import sys
import zipfile

ALLOWED = {
    # address: why it may stay
}
OWNERS = [b"instructure.com", b"instructure.design", b"instructure.io", b"inscloudgate.net", b"inseng.test", b"canvaslms.com",
          b"canvas.net", b"masteryconnect.com", b"pendo.io", b"crashlytics.com", b"firebase.com", b"firebaseio.com",
          b"googleapis.com", b"app-measurement.com", b"google-analytics.com", b"newrelic.com", b"nr-data.net", b"sentry.io",
          b"itunes.apple.com", b"apps.apple.com"]
SERVICES = [b"pendo.io", b"pendomanager", b"firebase", b"crashlytics", b"newrelic", b"sentrysdk", b"pandata"]
FRAMEWORK = re.compile(r"(Pendo|Firebase|FBL|GoogleDataTransport|GoogleUtilities|GUL|nanopb|Promises|NewRelic|Sentry)[^/]*\.(framework|bundle)")
LOOK = re.compile(rb"[\w-]*(?:panda|canvas[-_ ]?logo|instructure|logomark|wordmark)[\w-]*", re.I)
PRINTABLE = re.compile(rb"[\x21-\x7e]{4,}")


def files(path):
    if os.path.isdir(path):
        for folder, _, names in os.walk(path):
            for name in names:
                full = os.path.join(folder, name)
                if not os.path.islink(full):
                    with open(full, "rb") as f:
                        yield os.path.relpath(full, path), f.read()
    else:
        with zipfile.ZipFile(path) as z:
            for name in z.namelist():
                if not name.endswith("/"):
                    yield name, z.read(name)


def words_with(data, low, part):
    """The whole printable word around each place where `part` is. Fast on big programs, because find() is."""
    at = low.find(part)
    while at >= 0:
        start = at
        while start > 0 and at - start < 200 and 0x21 <= data[start - 1] <= 0x7E:
            start -= 1
        word = PRINTABLE.match(data, start)
        yield word.group(0)[:220].decode()
        at = low.find(part, max(at + len(part), word.end()))


found, services, frameworks, look, schemes = {}, {}, set(), set(), set()
for name, data in files(sys.argv[1]):
    short = re.sub(r"^(Payload/)?[^/]+\.app/", "", name)
    low = data.lower()
    for part in OWNERS:
        for word in words_with(data, low, part):
            address = re.search(r"(?:https?://)?[\w.*%@-]*" + re.escape(part.decode()) + r"[\w./%?=&#:-]*", word, re.I)
            found.setdefault(address.group(0) if address else word, set()).add(short)
    for service in SERVICES:
        if count := low.count(service):
            services.setdefault(service.decode(), {})[short] = count
    if m := FRAMEWORK.search(name):
        frameworks.add(m.group(0))
    look.update(m.decode() for m in LOOK.findall(name.encode()))
    if name.endswith("Assets.car"):
        look.update(m.decode() for m in LOOK.findall(data))
    if name.endswith("Info.plist"):
        for kind in plistlib.loads(data).get("CFBundleURLTypes", []):
            schemes.update(kind.get("CFBundleURLSchemes", []))

bad = 0
print("ADDRESSES")
for address, places in sorted(found.items()):
    reason = next((why for allowed, why in ALLOWED.items() if allowed in address), None)
    bad += reason is None
    print(f"  {'stays: ' + reason if reason else 'FOUND'} | {address} | {', '.join(sorted(places)[:3])}")
print("NAMES OF TRACKING SERVICES IN THE PROGRAMS")
for service, places in sorted(services.items()):
    print(f"  {service}: {sum(places.values())} times in {', '.join(sorted(places)[:3])}")
print("TRACKING PACKAGES:", ", ".join(sorted(frameworks)) or "none")
print("APP LINKS:", ", ".join(sorted(schemes)) or "none")
print(f"PICTURES AND NAMES ({len(look)}):", ", ".join(sorted(look)) or "none")
sys.exit(1 if bad or services or frameworks or schemes or look else 0)

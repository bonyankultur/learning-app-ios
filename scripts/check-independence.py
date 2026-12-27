#!/usr/bin/env python3
"""check-independence.py <app folder, .ipa or .zip> [--before-dressing] [--owner-test] : finds each link to Instructure, each tracking
service, each foreign server for scripts and each closed package in a built app.

The upstream app belongs to Instructure and talks to its services. This copy must not. Run this on each build, so that
an update from upstream cannot bring a link back. dress-app.py removes the app links and puts our own Swedish
words in, so --before-dressing does not check those two. An address that may stay is listed below with its reason.

The test menu (Student/Student/TestMenu) lets everybody with the phone change the person. It may be only in the owner's own test
versions, and only for them --owner-test lets it pass.
"""
import json
import os
import plistlib
import re
import sys
import zipfile

ALLOWED = {
    # text: why it may stay
    "com.instructure.ios.teacher": "an internal name of a program part, not an address",
    "the address of our own crash service in the EU": "crash reports go only there, see SchoolTelemetry.swift",
    "https://docs.sentry.io/": "a help page named in a message of the crash package, never opened",
}
# Only the bare name, compared as a whole: an address with one more character is found as before.
ALLOWED_NAMES = {
    "instructure.com": "the app hides help links to it, see HelpLinkRoute.swift",
    "canvaslms.com": "the app hides help links to it, see HelpLinkRoute.swift",
}
ALLOWED_SERVICES = {
    "sentrysdk": "the crash package, which sends only to the school's own project, see SchoolTelemetry.swift",
    "crashlytics": "only in the name of the function shouldRecordInCrashlytics, no package",
}
ALLOWED_LOOK = {
    r"(Panda[A-Z]\w+|WhitePanda|no-match-panda)": "the name of an empty picture, see EmptyPanda.swift",
    r"student-logomark": "the name of a plain course icon in the widgets",
}
OWNERS = [b"instructure.com", b"instructure.design", b"instructure.io", b"inscloudgate.net", b"inseng.", b"canvaslms.com",
          b"canvas.net", b"instructuremedia.com", b"masteryconnect.com", b"pendo.io", b"crashlytics.com", b"firebase.com", b"firebaseio.com",
          b"googleapis.com", b"app-measurement.com", b"google-analytics.com", b"newrelic.com", b"nr-data.net", b"sentry.io",
          b"itunes.apple.com", b"apps.apple.com", b"cloudflare.com"]
# The last two are the names of a closed PDF package that we have no licence for. PDFs are shown with Apple's PDFKit.
SERVICES = [b"pendo.io", b"pendomanager", b"firebase", b"crashlytics", b"newrelic", b"sentrysdk", b"pandata", b"pspdf", b"nutrient"]
NOT_A_SERVICE = {b"pandata": b"spandata"}  # "span data" is a word of the crash package
FRAMEWORK = re.compile(r"(Pendo|Firebase|FBL|GoogleDataTransport|GoogleUtilities|GUL|nanopb|Promises|NewRelic|Sentry|PSPDF|Nutrient)[^/]*\.(framework|bundle)")
LOOK = re.compile(rb"[\w-]*(?:panda|canvas[-_ ]?logo|instructure|logomark|wordmark)[\w-]*", re.I)
# Words that the school does not use. Our own words are in texts/sv.json.
OLD_WORDS = re.compile(r"lärosät|student|omdöm|modul|anslag|inkorg|kursöversikt|betyg(?!sätt)", re.I)  # "betygsätt" is about the App Store
# The sign in TestMenu.swift, its words on the screen, and the names of its types. With capital letters, because "DefaultLogger" is no
# "FaultLog".
TEST_MENU = [b"TestMenu", b"Testmeny", b"FaultReport", b"FaultLog"]
PRINTABLE = re.compile(rb"[\x21-\x7e]{4,}")
# The school's own crash service. Its address is put into the signed app, and it may stand only in the app's own list.
# The address holds a key, so this check never prints it.
CRASH_ADDRESS = re.compile(r"https://[0-9a-f]+@o\d+\.ingest\.de\.sentry\.io/\d+")
OWN_CRASH_SERVICE = "the address of our own crash service in the EU"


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


found, services, frameworks, look, schemes, old_words, test_menu = {}, {}, set(), set(), set(), [], set()
for name, data in files(sys.argv[1]):
    short = re.sub(r"^(Payload/)?[^/]+\.app/", "", name)
    low = data.lower()
    for part in OWNERS:
        for word in words_with(data, low, part):
            if part == b"sentry.io" and CRASH_ADDRESS.search(word):
                place = OWN_CRASH_SERVICE if short == "Info.plist" else "a crash service address in the wrong place"
                found.setdefault(place, set()).add(short)
                continue
            address =re.search(r"(?:https?://)?[\w.*%@-]*" + re.escape(part.decode()) + r"[\w./%?=&#:-]*", word, re.I)
            found.setdefault(address.group(0) if address else word, set()).add(short)
    for service in SERVICES:
        if count := low.count(service) - (low.count(NOT_A_SERVICE[service]) if service in NOT_A_SERVICE else 0):
            services.setdefault(service.decode(), {})[short] = count
    test_menu.update(f"{part.decode()} in {short}" for part in TEST_MENU if part in data)
    if m := FRAMEWORK.search(name):
        frameworks.add(m.group(0))
    look.update(m.decode() for m in LOOK.findall(name.encode()))
    if name.endswith("Assets.car"):
        look.update(m.decode() for m in LOOK.findall(data))
    if "sv.lproj/Localizable.strings" in name and "--before-dressing" not in sys.argv:
        texts = plistlib.loads(data)
        for key, text in texts.items():
            if OLD_WORDS.search(json.dumps(text, ensure_ascii=False)):
                old_words.append(f"{short.split('/')[-3] if '/' in short[9:] else 'app'}: {json.dumps(text, ensure_ascii=False)[:90]}")
    if name.endswith("Info.plist"):
        for kind in [] if "--before-dressing" in sys.argv else plistlib.loads(data).get("CFBundleURLTypes", []):
            schemes.update(kind.get("CFBundleURLSchemes", []))

bad = 0
print("ADDRESSES")
for address, places in sorted(found.items()):
    reason = ALLOWED_NAMES.get(address) or next((why for allowed, why in ALLOWED.items() if allowed in address), None)
    bad += reason is None
    print(f"  {'stays: ' + reason if reason else 'FOUND'} | {address} | {', '.join(sorted(places)[:3])}")
print("NAMES OF TRACKING SERVICES AND CLOSED PACKAGES IN THE PROGRAMS")
for service, places in sorted(services.items()):
    reason = ALLOWED_SERVICES.get(service)
    bad += reason is None
    print(f"  {'stays: ' + reason if reason else 'FOUND'} | {service}: {sum(places.values())} times in {', '.join(sorted(places)[:3])}")
print("TRACKING AND CLOSED PACKAGES:", ", ".join(sorted(frameworks)) or "none")
print("APP LINKS:", ", ".join(sorted(schemes)) or "none")
print("OLD SWEDISH WORDS")
for text in old_words:
    print("  FOUND |", text)
print("PICTURES AND NAMES")
for pattern, reason in ALLOWED_LOOK.items():
    known = {x for x in look if re.fullmatch(pattern, x)}
    look -= known
    if known:
        print(f"  stays: {reason} | {len(known)}")
print("  FOUND |", ", ".join(sorted(look)) or "nothing else")
print("TEST MENU")
is_owner_test = "--owner-test" in sys.argv
print(f"  {'stays: a test version of the owner' if is_owner_test else 'FOUND'} | {', '.join(sorted(test_menu))}" if test_menu else "  none")
sys.exit(1 if bad or frameworks or schemes or look or old_words or (test_menu and not is_owner_test) else 0)

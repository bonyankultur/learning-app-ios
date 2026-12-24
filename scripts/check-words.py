#!/usr/bin/env python3
"""check-words.py : compares our Swedish words in texts/sv.json with the texts of the app. It needs no build.

A text has codes such as %@ and %d for its names and numbers. The app stops, or shows nonsense, if our text has other codes
than the English one. A key that the app no longer has does nothing, for example after an update from upstream.
"""
import json
import os
import re
import sys

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
SOURCES = {"Student": "Student/Student/Localizable.xcstrings", "Core": "Core/Core/Resources/Localizable.xcstrings",
           "Teacher": "Teacher/Teacher/Localizable.xcstrings", "Parent": "Parent/Parent/Localizable.xcstrings"}
CODE = re.compile(r"%(?:(\d+)\$)?[-+0 #]*[\d.]*((?:hh|h|ll|l|q|t|z)?[@dioufgGeEsxXcp]|%)")


def codes(text):
    """The codes with their places, so that "%2$@ %1$@" is the same as "%@ %@"."""
    found = [(m.group(1), m.group(2)) for m in CODE.finditer(text) if m.group(2) != "%"]
    return sorted((int(place or number), code) for number, (place, code) in enumerate(found, 1))


faults = []
with open(f"{ROOT}/texts/sv.json") as f:
    words = json.load(f)
for part, texts in words.items():
    with open(f"{ROOT}/{SOURCES[part]}") as f:
        source = json.load(f)["strings"]
    for key, ours in texts.items():
        if key not in source:
            faults.append(f"{part}: the app has no text {key[:80]!r}")
            continue
        places = source[key].get("localizations", {})
        if "sv" not in places:
            faults.append(f"{part}: no Swedish text to replace, put it in {SOURCES[part]}: {key[:80]!r}")
        # The codes of a number text are inside its forms, and those are not compared here.
        english = places.get("en", {}).get("stringUnit", {}).get("value", key)
        if isinstance(ours, str) and codes(english) != codes(ours):
            faults.append(f"{part}: other codes than in English: {key[:80]!r} -> {ours[:80]!r}")
print("\n".join(faults) or f"{sum(map(len, words.values()))} words, no fault")
sys.exit(bool(faults))

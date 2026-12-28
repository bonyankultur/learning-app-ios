#!/usr/bin/env python3
"""dress-app.py <Student.app> <folder> : gives a built app the name, the icon and the pictures of one school.

The public code has no school in it. A school keeps this folder private, and runs this before it signs the app:
  school.json              {"name": ..., "version": ..., "build": ..., "login": {...}}   login: see SchoolLogin.swift
                           "crash_reports": address of the school's Sentry project, "environment": see SchoolTelemetry.swift
  icon-120.png and icon-152.png, icon-167.png, icon-180.png
  SchoolLogo@3x.png        for the start page, 200 points wide. SchoolLogoDark@3x.png is for dark mode.
  SchoolSymbol@3x.png      for the loading page, up to 200 points wide (600 pixels). SchoolSymbolDark@3x.png is for dark mode.
The Swedish words in texts/sv.json go in at the same time.
A missing picture is not a fault: the app then shows the name, or a spinner. Sign the app again after this.
"""
import json
import os
import plistlib
import re
import shutil
import sys

ICONS = {"icon-120.png": "SchoolIcon60x60@2x.png", "icon-180.png": "SchoolIcon60x60@3x.png",
         "icon-152.png": "SchoolIcon76x76@2x~ipad.png", "icon-167.png": "SchoolIcon83.5x83.5@2x~ipad.png"}


# Our own words for the texts of the upstream app: {part: {English text: Swedish text}}.
WORDS = os.path.join(os.path.dirname(os.path.abspath(__file__)), "../texts/sv.json")
PARTS = {"Student": "", "Core": "Frameworks/Core.framework/", "Teacher": "Frameworks/TeacherKit.framework/",
         "Parent": "Frameworks/ParentKit.framework/"}


# All that SchoolLogin.swift reads. The app takes another word, or another kind of value, as if the word were missing. It would then show what
# the school wants to switch off. So a slip of the pen must stop the signing.
YES_OR_NO = {"push", "pushTest", "pupils", "callHome"}
LOGIN = {"host", "clientID", "clientSecret", "color", "privacy", "support", "source"} | YES_OR_NO
# All that this script reads outside "login".
OUTSIDE = {"name", "version", "build", "login", "crash_reports", "environment"}


def check_login(school):
    """Prints what the app will show, and no value."""
    login = school.get("login", {})
    wrong = [f"'{word}' in 'login' is not known" for word in sorted(set(login) - LOGIN)]
    wrong += [f"'{word}' must stand in 'login'" for word in sorted(set(school) & LOGIN)]
    wrong += [f"'{word}' is not known" for word in sorted(set(school) - OUTSIDE - LOGIN)]
    wrong += [f"'{word}' must be true or false" for word in sorted(set(login) & YES_OR_NO) if not isinstance(login[word], bool)]
    support = login.get("support")
    if support is not None and not (isinstance(support, str) and re.fullmatch(r"[^@\s]+@[^@\s]+\.[^@\s.]+", support)):
        wrong.append("'support' must be a mail address")
    source = login.get("source")
    if source is not None and not (isinstance(source, str) and re.fullmatch(r"https://[^\s/]+\.[^\s]+", source)):
        wrong.append("'source' must be an https address")
    elif source and re.search(r"[{}]", source.replace("{version}", "")):
        # The app fills in only this word. With a slip of the pen the address would lead nowhere.
        wrong.append("'source' can hold only {version}")
    if wrong:
        sys.exit("school.json: " + "; ".join(wrong))
    if login:
        pupils = login.get("pupils", True)
        words = {True: "yes", False: "no"}
        print(f"pupils: {words[pupils]}, call home: {words[login.get('callHome', pupils)]}, support: {'set' if support else 'none'}")
        if not source:
            # The licence asks for it as soon as somebody else gets the app.
            print("WARNING: no 'source'. Do not give this version to other people: the app does not say where its source code is")


def use_our_words(app):
    """Lays our words over the texts in the built app. So an update from upstream does not bring the old words back,
    and a new word needs no compile. A text that the app no longer has is only reported."""
    with open(WORDS) as f:
        words = json.load(f)
    for part, texts in words.items():
        left = dict(texts)
        for name in ("Localizable.strings", "Localizable.stringsdict"):
            path = f"{app}/{PARTS[part]}sv.lproj/{name}"
            if not os.path.exists(path):
                continue
            with open(path, "rb") as f:
                old = plistlib.load(f)
            new = {key: left.pop(key) for key in list(left) if key in old}
            # A number text must stay a number text, or the app shows its code.
            assert all(isinstance(old[key], type(value)) for key, value in new.items()), path
            with open(path, "wb") as f:
                plistlib.dump({**old, **new}, f, fmt=plistlib.FMT_BINARY)
        for key in left:
            print(f"no longer in the app, {part}: {key[:70]!r}")


def dress(app, folder):
    with open(f"{folder}/school.json") as f:
        school = json.load(f)
    check_login(school)
    use_our_words(app)
    path = f"{app}/Info.plist"
    with open(path, "rb") as f:
        info = plistlib.load(f)

    info.update(CFBundleDisplayName=school["name"], CFBundleSpokenName=school["name"],
                CFBundleVersion=str(school["build"]), CFBundleShortVersionString=school["version"])
    if "login" in school:
        info["SchoolLogin"] = school["login"]
    if "crash_reports" in school:
        info.update(SentryDSN=school["crash_reports"], SentryEnvironment=school["environment"])
    # No link from outside may open a login here, and the first system screen stays plain.
    for key in ("CFBundleURLTypes", "UILaunchStoryboardName", "NSUserActivityTypes"):
        info.pop(key, None)
    info["UILaunchScreen"] = {}
    # The parts carry the links of their old apps. They do nothing there, but they are not ours.
    for part in os.listdir(f"{app}/Frameworks"):
        part = f"{app}/Frameworks/{part}/Info.plist"
        if os.path.exists(part):
            with open(part, "rb") as f:
                values = plistlib.load(f)
            if values.pop("CFBundleURLTypes", None):
                with open(part, "wb") as f:
                    plistlib.dump(values, f, fmt=plistlib.FMT_BINARY)

    def put(source, target):
        shutil.copyfile(f"{folder}/{source}", f"{app}/{target}")
        os.chmod(f"{app}/{target}", 0o644)

    # Loose files, because the asset catalog cannot change after the build.
    for old in os.listdir(app):
        if old.startswith("AppIcon"):
            os.remove(f"{app}/{old}")
    for source, target in ICONS.items():
        put(source, target)
    info["CFBundleIcons"] = {"CFBundlePrimaryIcon": {"CFBundleIconFiles": ["SchoolIcon60x60"]}}
    info["CFBundleIcons~ipad"] = {"CFBundlePrimaryIcon": {
        "CFBundleIconFiles": ["SchoolIcon60x60", "SchoolIcon76x76", "SchoolIcon83.5x83.5"]}}
    for name in os.listdir(folder):
        if name.startswith(("SchoolLogo", "SchoolSymbol")):
            put(name, name)

    # The names also exist once for each language.
    for name in os.listdir(app):
        strings = f"{app}/{name}/InfoPlist.strings"
        if name.endswith(".lproj") and os.path.exists(strings):
            with open(strings, "rb") as f:
                texts = plistlib.load(f)
            for key in ("CFBundleDisplayName", "CFBundleSpokenName", "CFBundleName"):
                if key in texts:
                    texts[key] = school["name"]
            with open(strings, "wb") as f:
                plistlib.dump(texts, f, fmt=plistlib.FMT_BINARY)
    with open(path, "wb") as f:
        plistlib.dump(info, f, fmt=plistlib.FMT_BINARY)
    return info


if __name__ == "__main__":
    dress(sys.argv[1], sys.argv[2])

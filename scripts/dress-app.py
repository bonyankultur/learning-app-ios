#!/usr/bin/env python3
"""dress-app.py <Student.app> <folder> : gives a built app the name, the icon and the pictures of one school.

The public code has no school in it. A school keeps this folder private, and runs this before it signs the app:
  school.json              {"name": ..., "version": ..., "build": ..., "login": {...}}   login: see SchoolLogin.swift
  icon-120.png and icon-152.png, icon-167.png, icon-180.png
  SchoolLogo@3x.png        for the start page, 200 points wide. SchoolLogoDark@3x.png is for dark mode.
  SchoolSymbol@3x.png      for the loading page, 96 points wide. SchoolSymbolDark@3x.png is for dark mode.
A missing picture is not a fault: the app then shows the name, or a spinner. Sign the app again after this.
"""
import json
import os
import plistlib
import shutil
import sys

ICONS = {"icon-120.png": "SchoolIcon60x60@2x.png", "icon-180.png": "SchoolIcon60x60@3x.png",
         "icon-152.png": "SchoolIcon76x76@2x~ipad.png", "icon-167.png": "SchoolIcon83.5x83.5@2x~ipad.png"}


def dress(app, folder):
    with open(f"{folder}/school.json") as f:
        school = json.load(f)
    path = f"{app}/Info.plist"
    with open(path, "rb") as f:
        info = plistlib.load(f)

    info.update(CFBundleDisplayName=school["name"], CFBundleSpokenName=school["name"],
                CFBundleVersion=str(school["build"]), CFBundleShortVersionString=school["version"])
    if "login" in school:
        info["SchoolLogin"] = school["login"]
    # No link from outside may open a login here, and the first system screen stays plain.
    for key in ("CFBundleURLTypes", "UILaunchStoryboardName", "NSUserActivityTypes"):
        info.pop(key, None)
    info["UILaunchScreen"] = {}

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

#!/usr/bin/env python3
"""check-web-stores.py : finds each web view that would use the store that all people on the device share. It needs no build.

Each person has a store of their own for logins and drafts in web pages, see WebStore.swift. `CoreWebView` takes it by itself. A web view of the
system does not, so its settings must name a store. A web view in a storyboard cannot have one.
"""
import os
import re
import subprocess
import sys

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
# Not in our app, or not in the app at all.
LEFT_OUT = re.compile(r"^(Horizon|packages/HorizonUI|TabProof)/|Tests/|TestsFoundation/")
SHARED = {"Core/Core/Common/CommonUI/CoreWebView/Model/WebStore.swift", "Core/Core/Common/CommonModels/AppEnvironment/AppEnvironment.swift"}
SETTINGS = re.compile(r"WKWebViewConfiguration(\(\)|\.init\(\)| *= *\.init\(\))|[cC]onfiguration: *\.init\(\)")
# These two are looked at: both begin with the settings of the app.
OWN_KIND = re.compile(r"\bclass (?!(CoreWebView|ImageWrapperUIKitWebView)\b)\w+[^{]*: *WKWebView\b")
MAKES_SETTINGS = {"Core/Core/Common/CommonUI/CoreWebView/Model/DefaultWKWebViewConfiguration.swift"}

files = subprocess.run(["git", "-C", ROOT, "ls-files", "-co", "--exclude-standard", "*.swift", "*.storyboard", "*.xib"],
                       capture_output=True, text=True, check=True).stdout.splitlines()
faults = []
for name in files:
    path = f"{ROOT}/{name}"
    if LEFT_OUT.search(name) or not os.path.exists(path):
        continue
    with open(path) as f:
        lines = f.read().splitlines()
    for number, line in enumerate(lines, 1):
        near = "\n".join(lines[number - 1:number + 3])
        if "<wkWebView" in line:
            faults.append(f"{name}:{number}: a web view in a storyboard, use CoreWebView.embed(in:)")
        elif OWN_KIND.search(line):
            faults.append(f"{name}:{number}: a new kind of web view, make it from CoreWebView")
        elif re.search(r"\bWKWebView(\.init)?\(|: *WKWebView *= *\.init\(", line) and "configuration:" not in near:
            faults.append(f"{name}:{number}: a web view without settings")
        elif SETTINGS.search(line) and "URLSession" not in line and ".websiteDataStore = " not in near and name not in MAKES_SETTINGS:
            faults.append(f"{name}:{number}: settings without a store")
        elif "WKWebsiteDataStore.default()" in line and name not in SHARED:
            faults.append(f"{name}:{number}: the store that all people share")
print("\n".join(faults) or "each web view has a store of its own person")
sys.exit(bool(faults))

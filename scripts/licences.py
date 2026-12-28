#!/usr/bin/env python3
"""licences.py [make] : the list behind the page "Licences" in the app, Core/Core/Resources/licences.json.

Without a word it only checks, needs no build and no network, and stops with a fault if
  - a package has another version in Package.resolved than in the list, or is missing there,
  - a font, a web script or an animation in the app belongs to no part of the list, or has changed since the list was made.
"make" writes the list again. It takes the text of each package at exactly the version that the app ships, so it needs the network.
Read the difference before you commit it: a new version can have another licence.
"""
import hashlib
import json
import os
import re
import subprocess
import sys
import urllib.request

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
LIST = "Core/Core/Resources/licences.json"
PACKAGES = "Canvas.xcworkspace/xcshareddata/swiftpm/Package.resolved"
FONTS = "Core/Core/Resources/Fonts/"
INSTUI = "packages/InstUI/Resources/Fonts/"
SCRIPTS = "Core/Core/Resources/WebScripts/"
RAW = "https://raw.githubusercontent.com/"
OPEN_FONT = "SIL Open Font License 1.1"

# What is not a package. "text": a file here, or an address at a fixed version. "files": all files of the part, as the beginnings of their paths.
PARTS = [
    {"name": "Atkinson Hyperlegible Next", "version": "2.001", "licence": OPEN_FONT, "files": [INSTUI + "Atkinson_Hyperlegible_Next/"],
     "text": INSTUI + "Atkinson_Hyperlegible_Next/AtkinsonHyperlegibleNext-OFL.txt"},
    {"name": "Balsamiq Sans", "version": "1.010", "licence": OPEN_FONT, "files": [FONTS + "balsamiq_", FONTS + "font_balsamiq_"],
     "text": RAW + "balsamiq/balsamiqsans/0e7a7e0d549a4ed88a0de2a184701cf38b996c18/OFL.txt"},
    {"name": "Figtree", "version": "2.001", "licence": OPEN_FONT, "files": [FONTS + "font_figtree_"],
     "text": RAW + "erikdkennedy/figtree/f54cce0f0a84f6b19ba3a951531d58a4d1688b4b/OFL.txt"},
    {"name": "Inclusive Sans", "version": "2.004", "licence": OPEN_FONT, "files": [INSTUI + "Inclusive_Sans/"],
     "text": INSTUI + "Inclusive_Sans/InclusiveSans-OFL.txt"},
    {"name": "jQuery", "version": "1.7.2", "licence": "MIT", "files": [SCRIPTS + "jquery"], "text": SCRIPTS + "jquery-LICENSE.txt"},
    {"name": "Lato", "version": "1.104", "licence": OPEN_FONT, "files": [FONTS + "lato_", FONTS + "font_lato_", INSTUI + "Lato/"],
     "text": INSTUI + "Lato/Lato-OFL.txt"},
    {"name": "MathJax", "version": "2.7.7", "licence": "Apache License 2.0", "files": [SCRIPTS + "mathjax"],
     "text": SCRIPTS + "mathjax-LICENSE.txt"},
    # The version stands in the last line of the file, and the file is the same as the official one.
    {"name": "Preact", "version": "10.4.4", "licence": "MIT",
     "files": ["Core/Core/Features/Discussions/Discussion/Model/Utilities/preact"], "text": RAW + "preactjs/preact/10.4.4/LICENSE"},
    {"name": "Scheherazade New", "version": "4.500", "licence": OPEN_FONT, "files": [FONTS + "ScheherazadeNew-"],
     "text": FONTS + "ScheherazadeNew-OFL.txt"},
]
# Files of Canvas itself.
CANVAS = {"Core/Core/Common/CommonUI/CoreWebView/Model/Features/CanvasLTIPostMessageHandler.js",
          "Core/Core/Common/CommonUI/RichContentEditor/RichContentEditor.css",
          "Core/Core/Common/CommonUI/RichContentEditor/RichContentEditor.js",
          # In Canvas since 19 August 2022. Neither the file nor the history of Canvas names a source.
          "Core/Core/Resources/Animations/confetti.json"}
IN_THE_APP = re.compile(r"^(Core/Core|Student/Student|Teacher/Teacher|Parent/Parent|packages/InstUI)/"
                        r"(.*\.(ttf|otf|woff2?|js|css|lottie)|.*/Animations/.*\.json)$")


def read(path):
    with open(f"{ROOT}/{path}", "rb") as f:
        return f.read()


def pins():
    """{name: (address, version)}"""
    return {pin["identity"]: (pin["location"].removesuffix(".git"), pin["state"].get("version") or pin["state"]["revision"])
            for pin in json.loads(read(PACKAGES))["pins"]}


def files_in_the_app():
    names = subprocess.run(["git", "-C", ROOT, "ls-files", "-co", "--exclude-standard"], capture_output=True, text=True, check=True).stdout
    return [name for name in names.splitlines() if IN_THE_APP.search(name) and os.path.exists(f"{ROOT}/{name}")]


def files_of(part, names):
    return sorted(name for name in names if name.startswith(tuple(part["files"])))


def mark(names):
    """One short mark for the content of all files of a part."""
    return hashlib.sha256(b"".join(hashlib.sha256(read(name)).digest() for name in names)).hexdigest()[:16]


def fetch(address):
    with urllib.request.urlopen(address, timeout=30) as answer:
        return answer.read()


def package_text(address, version):
    for name in ("LICENSE", "LICENSE.md", "LICENSE.txt"):
        try:
            source = f"{RAW}{address.removeprefix('https://github.com/')}/{version}/{name}"
            return source, fetch(source).decode()
        except urllib.error.HTTPError:
            continue
    sys.exit(f"no licence found: {address} {version}")


def kind(text):
    if "Permission is hereby granted, free of charge" in text:
        return "MIT"
    if "Apache License" in text and "Version 2.0" in text:
        return "Apache License 2.0"
    sys.exit("a licence that this script does not know: " + text[:80])


def make():
    names = files_in_the_app()
    parts = []
    for part in PARTS:
        source = part["text"]
        text = (fetch(source) if source.startswith("https:") else read(source)).decode()
        parts.append({"name": part["name"], "version": part["version"], "licence": part["licence"], "source": source,
                      "files": mark(files_of(part, names)), "text": text.strip()})
    for name, (address, version) in pins().items():
        source, text = package_text(address, version)
        parts.append({"name": address.split("/")[-1], "package": name, "version": version, "licence": kind(text), "source": source,
                      "text": text.strip()})
    parts.sort(key=lambda part: part["name"].lower())
    app = {"name": "Canvas", "licence": "GNU Affero General Public License 3", "source": ".github/LICENSE",
           "text": read(".github/LICENSE").decode().strip("\n")}
    with open(f"{ROOT}/{LIST}", "w") as f:
        json.dump({"app": app, "parts": parts}, f, ensure_ascii=False, indent=1)
        f.write("\n")


def check():
    listed = json.loads(read(LIST))
    faults = []
    if listed["app"]["text"] != read(".github/LICENSE").decode().strip("\n"):
        faults.append("the licence of the app is another one than in .github/LICENSE")
    ours = {part["package"]: part["version"] for part in listed["parts"] if "package" in part}
    shipped = {name: version for name, (_, version) in pins().items()}
    for name in sorted(set(ours) | set(shipped)):
        if ours.get(name) != shipped.get(name):
            faults.append(f"package {name}: {shipped.get(name) or 'not'} in the app, {ours.get(name) or 'not'} in the list")
    names = files_in_the_app()
    known = {part["name"]: part for part in listed["parts"] if "files" in part}
    for part in PARTS:
        if mark(files_of(part, names)) != known.get(part["name"], {}).get("files"):
            faults.append(f"{part['name']}: its files have changed. Is it another version?")
    of_parts = {name for part in PARTS for name in files_of(part, names)}
    faults += [f"whose is it? {name}" for name in names if name not in of_parts and name not in CANVAS]
    faults += [f"no text: {part['name']}" for part in listed["parts"] if len(part["text"]) < 400]
    print("\n".join(faults) or f"{len(listed['parts'])} parts, each with its licence")
    if faults:
        sys.exit("Look at each part, then: python3 scripts/licences.py make")


if __name__ == "__main__":
    make() if sys.argv[1:] == ["make"] else check()

#!/usr/bin/env python3
"""pack-mathjax.py <folder of the npm package mathjax 2.7.7> : makes Core/Core/Resources/WebScripts/mathjax.js.

MathJax draws the formulas in course pages. It normally loads its parts one by one from a server. The app must not ask
a foreign server for scripts, and a formula must show without a network, so this puts all parts in one file. The parts
themselves are not changed. They draw with SVG, because that form needs no font files.
"""
import json
import os
import re
import sys

PACKAGE = sys.argv[1]
TARGET = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "Core/Core/Resources/WebScripts")
CONFIG = "TeX-AMS-MML_SVG.js"
FOLDERS = ["jax/input/TeX", "jax/input/MathML", "jax/element/mml", "jax/output/SVG/autoload", "jax/output/SVG/fonts/TeX", "extensions/TeX"]
FILES = [f"config/{CONFIG}", "jax/output/SVG/config.js", "jax/output/SVG/jax.js", "jax/element/mml/jax.js", "extensions/tex2jax.js",
         "extensions/mml2jax.js", "extensions/MathEvents.js", "extensions/MathZoom.js", "extensions/MathMenu.js", "extensions/toMathML.js"]

START = """/* MathJax 2.7.7, https://github.com/mathjax/MathJax
   Copyright (c) 2009-2020 The MathJax Consortium. Apache License 2.0, see mathjax-LICENSE.txt.
   Made by scripts/pack-mathjax.py from the npm package. Do not change it by hand. */
(function () {
if (window.MathJax && window.MathJax.Hub) return;
var parts = {
"""
SETUP = """
};
window.MathJax = {
  root: 'mathjax-in-app',
  config: [%s],
  displayAlign: 'inherit',
  messageStyle: 'none',
  showMathMenu: false,
  AuthorInit: function () {
    MathJax.Ajax.loader.JS = function (file, callback) {
      var ajax = this, part = parts[this.fileName(file)];
      this.loading[file] = { callback: callback, status: this.STATUS.OK, message: MathJax.Message.File(file) };
      setTimeout(function () { part ? part() : ajax.loadTimeout(file) }, 0);
    };
  }
};
""" % json.dumps(CONFIG)


def read(name):
    with open(os.path.join(PACKAGE, name), encoding="utf-8") as f:
        return f.read()


def without_notice(text):
    """The notice of the MathJax Consortium stands once, at the top of the file. The notice of another author stays in its part."""
    notice = re.match(r"\s*/\*.*?\*/\s*", text, flags=re.S)
    if notice and re.findall(r"Copyright.*", notice[0]) and all("The MathJax Consortium" in line for line in re.findall(r"Copyright.*", notice[0])):
        return text[notice.end():]
    return text


# The config file holds these parts already.
preloaded = re.findall(r'"\[MathJax\]/([^"]+)"', read(f"config/{CONFIG}").split(");", 1)[0])
assert json.loads(read("package.json"))["version"] == "2.7.7"
names = set(FILES)
for folder in FOLDERS:
    for place, _, files in os.walk(os.path.join(PACKAGE, folder)):
        names.update(os.path.relpath(os.path.join(place, name), PACKAGE) for name in files if name.endswith(".js"))

names -= set(preloaded)

os.makedirs(TARGET, exist_ok=True)
with open(os.path.join(TARGET, "mathjax.js"), "w", encoding="utf-8") as f:
    f.write(START)
    f.write(",\n".join(f'"[MathJax]/{name}": function () {{\n{without_notice(read(name))}\n}}' for name in sorted(names)))
    f.write(SETUP)
    f.write(without_notice(read("MathJax.js")))
    f.write("\n})();\n")
with open(os.path.join(TARGET, "mathjax-LICENSE.txt"), "w", encoding="utf-8") as f:
    f.write(read("LICENSE"))
print(len(names), "parts")

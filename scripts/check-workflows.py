#!/usr/bin/env python3
"""Goes red when a secret can reach a step of a GitHub workflow that does not need it.

Each action and each script of a job can read what its step gets, and here the log is public too. So a secret, or a
right of the job's token above `contents: read`, is red until it stands on the list below with its reason. Reviewers:
read a new line of that list as carefully as code. The rules around it close the ways past the list: an action that
can change, a start by a stranger, a script made from a title, a token left on the disk, another machine.

The files are read with PyYAML, not searched as text, so a comment never counts and another way to write the same thing
does. PyYAML is a part of GitHub's ubuntu-24.04 image (package python3-yaml).

It cannot see what a script does with a secret that it may have, for example write it to a file.
"""
import os
import pathlib
import re
import subprocess
import sys

try:
    import yaml
except ImportError:
    sys.exit("This check needs PyYAML for this python3 (Ubuntu: apt install python3-yaml).")

SIMULATOR = ".github/workflows/ios-simulator-run.yml"
# (file, job, step): ({secrets or rights}, why the step needs them).
# The step is its name. For a whole job it is "(all steps)", for the rights of its token "(rights)".
ALLOWED = {
    (SIMULATOR, "student", "Reach the test server"): ({"TEST_SERVER_HOST"}, "asks the server for its login page before the long build"),
    (SIMULATOR, "student", "Put the school's pictures into the app"): (
        {"TEST_SCHOOL_1", "TEST_SCHOOL_2", "TEST_SCHOOL_3"}, "the hidden name, icon and pictures, in three parts"),
    (SIMULATOR, "student", "Log in on the test server"): (
        {"TEST_SERVER_HOST", "TEST_APP_KEY_ID", "TEST_APP_KEY_SECRET", "TEST_PEOPLE", "TEST_PASSWORD"}, "the login itself"),
    (SIMULATOR, "student", "Encrypt the login test's result"): ({"TEST_APP_KEY_SECRET"}, "the password of the encrypted result"),
}
# All three are standard runners: "free and unlimited on public repositories", see "GitHub-hosted runners reference" in GitHub's docs.
RUNNERS = {"ubuntu-24.04", "macos-26", "xcode-27"}
RUNNERS_WHY = "The -large and -xlarge ones always cost money, and a self-hosted one runs public code on a private machine."

ROOT = pathlib.Path(__file__).resolve().parent.parent
ME = pathlib.Path(__file__).resolve().relative_to(ROOT)
EVERY = "EVERY SECRET"
EXPRESSION = re.compile(r"\$\{\{((?:'[^']*'|[^'])*?)\}\}")
SECRET = re.compile(r"(?<![\w.-])secrets(?![\w-])(?:\s*\.\s*([\w-]+)|\s*\[\s*'([^']+)'\s*\])?", re.I)
# github.token, github['token'] and the whole of github, as in toJSON(github): the token is in it.
TOKEN = re.compile(r"(?<![\w.-])github(?![\w-])(?!\s*\.\s*(?!token\b)[a-z_])", re.I)
# What a stranger can write: the event, the names of branches, the inputs, and `env`, which can hold one of them.
PASTED = re.compile(r"(?<![\w.-])(github\s*(\.\s*(event|head_ref|base_ref|ref|ref_name)\b|\[)|inputs\b|env\b)", re.I)
HAND_ON = re.compile(r"GITHUB_(ENV|OUTPUT|STATE)\b")


class Loader(yaml.BaseLoader):
    """Keeps each value as text (`on` stays `on`) and refuses a key that stands twice, because the first would be hidden."""

    def construct_mapping(self, node, deep=False):
        keys = [key.value for key, _ in node.value]
        if len(keys) != len(set(map(str, keys))):
            raise yaml.constructor.ConstructorError(None, None, "a key stands twice", node.start_mark)
        return super().construct_mapping(node, deep)


def texts(part, key=""):
    """Each text in a part of the file, with the key that it stands under."""
    if isinstance(part, dict):
        for name, value in part.items():
            yield "", name
            yield from texts(value, name)
    elif isinstance(part, list):
        for value in part:
            yield from texts(value, key)
    else:
        yield key, part


def secrets_in(part):
    found = set()
    for key, text in texts(part):
        if key == "secrets" and text.lower() == "inherit":
            found.add(EVERY)
        for code in [text] if key == "if" else EXPRESSION.findall(text):
            found |= {(m[1] or m[2] or EVERY).upper() for m in SECRET.finditer(code)}
            if TOKEN.search(code):
                found.add("GITHUB_TOKEN")
    return found


def rights_in(permissions):
    if isinstance(permissions, dict):
        return {f"{k}: {v}" for k, v in permissions.items() if v != "none" and (k, v) != ("contents", "read")}
    return {permissions or "the default rights"}


def check(path, file, fault, used):
    def take(job, step, things, advice):
        used.setdefault((path, job, step), set()).update(things)
        extra = things - ALLOWED.get((path, job, step), (set(), ""))[0]
        if extra:
            fault(path, job, step, f"gets {', '.join(sorted(extra))}. {advice} If it is needed, put it on the list ALLOWED in {ME} with the reason.")

    def action(job, step, part):
        uses = part.get("uses", "")
        if uses and not uses.startswith("./") and not re.fullmatch(r"[^@]+@[0-9a-f]{40}", uses):
            fault(path, job, step, f"uses {uses}. A tag can move to other code. Pin the full 40-character commit and put the version in a comment.")
        if uses.lower().startswith("actions/checkout@") and str((part.get("with") or {}).get("persist-credentials")).lower() != "false":
            fault(path, job, step, "leaves the token of GitHub on the disk for all later steps. Add `persist-credentials: false` under `with:`.")

    everywhere = "Each step below can read it. Give it only to the `env:` of the step that needs it."
    take("(all jobs)", "(all steps)", secrets_in({k: v for k, v in file.items() if k not in ("jobs", "runs")}), everywhere)
    events = file.get("on", [])
    for event in {"pull_request_target", "workflow_run"} & set([events] if isinstance(events, str) else events):
        fault(path, "(all jobs)", "(start)", f"starts on {event}. That gives the secrets to a run that a stranger can cause. Use pull_request.")

    is_action = "runs" in file
    for job, body in ({"(action)": file["runs"]} if is_action else file["jobs"]).items():
        take(job, "(all steps)", secrets_in({k: v for k, v in body.items() if k != "steps"}), everywhere)
        action(job, "(whole job)", body)
        if not is_action:
            take(job, "(rights)", rights_in(body.get("permissions", file.get("permissions"))), "Set `permissions:` to `contents: read` and no more.")
            if "uses" not in body:
                runner = body.get("runs-on")
                labels = [runner] if isinstance(runner, str) else runner if isinstance(runner, list) else [str(runner)]
                for label in [x for x in labels if x not in RUNNERS] or ([] if labels else ["nothing"]):
                    fault(path, job, "(runs-on)", f"runs on {label}. Permitted, as plain text: {', '.join(sorted(RUNNERS))}. {RUNNERS_WHY}")
        names = set()
        for number, step in enumerate(body.get("steps", []), 1):
            name = step.get("name") or step.get("uses") or f"step {number}"
            if name in names:  # a second step cannot use the place of the first on the list
                name = f"{name} (step {number})"
            names.add(name)
            secrets = secrets_in(step)
            take(job, name, secrets, "Does this step need it? If not, take it away.")
            action(job, name, step)
            run = step.get("run", "")
            if secrets and HAND_ON.search(run):
                fault(path, job, name, "has a secret and writes to GITHUB_ENV, GITHUB_OUTPUT or GITHUB_STATE. Later steps can read that. Do the two in separate steps.")
            for code in EXPRESSION.findall(run) + EXPRESSION.findall((step.get("with") or {}).get("script", "")):
                if PASTED.search(code):
                    fault(path, job, name, f"puts ${{{{{code}}}}} directly into a script. A title or branch name can hold a command. Put it in `env:` and use \"$NAME\".")


def main():
    faults, used, count = [], {}, 0

    def fault(path, job, step, text):
        line = " ".join(f"{path}, job {job}, {step}: {text}".split())
        faults.append(f"::error file={path}::{line}" if os.environ.get("GITHUB_ACTIONS") else line)

    # New files count too, before they are committed. An action of our own can be in any folder.
    names = subprocess.run(["git", "ls-files", "-co", "--exclude-standard", "--", ":(glob).github/workflows/*", ":(glob)**/action.y*ml"],
                           cwd=ROOT, check=True, capture_output=True, text=True).stdout.splitlines()
    for path in sorted({n for n in names if n.endswith((".yml", ".yaml")) and (ROOT / n).exists()}):
        count += 1
        try:
            check(path, yaml.load((ROOT / path).read_text(encoding="utf-8"), Loader), fault, used)
        except (yaml.YAMLError, AttributeError, KeyError, TypeError, ValueError) as error:
            fault(path, "?", "?", f"cannot be read as a workflow, so it is not checked: {type(error).__name__} {error}")
    if not count:
        fault(".github/workflows", "?", "?", "no workflow file found, so nothing was checked.")
    for (path, job, step), (things, reason) in ALLOWED.items():
        if left := things - used.get((path, job, step), set()):
            fault(path, job, step, f"does not get {', '.join(sorted(left))} any more. Take it off the list ALLOWED in {ME}.")
        if not reason:
            fault(path, job, step, f"stands on the list ALLOWED in {ME} without a reason.")
    print("\n".join(faults) or f"{count} workflow files: no secret goes to a step that is not on the list.")
    return 1 if faults else 0


if __name__ == "__main__":
    sys.exit(main())

#!/usr/bin/env python3
"""run-unit-tests.py : runs the unit tests that unit-tests.yml has built. The place of the logs, the simulator, the scheme and the test
target come from the environment of the workflow.

A full run starts hundreds of web processes, and on iOS 27 some of them need more than a minute to start on a GitHub Mac. Tests that wait
for a web page or for a free thread then turn red, and longer limits of time would hide real faults. So after a red full run, the red
classes run one more time, alone. The run is red only if a test is red alone too. Both results stay in the log: a test that is often
red under load needs a repair as well.

There is no second run when that would hide something: after a run with chosen classes, with more than 15 red classes, or if the first run
did not come to its end.
"""
import os
import pathlib
import re
import subprocess
import sys

MOST_CLASSES = 15
SHOWN = re.compile(r"error:|Test Case .* failed|Executed .* tests?|\*\* TEST|Restarting after|encountered an error")
# The app that hosts the tests has crashed. Xcode names the test and starts the app again for the rest.
CRASH = re.compile(r"Restarting after .*? in (?:-\[)?(?:\w+\.)?(\w+)[. ](\w+)")
END = re.compile(r"Test Suite '(?:All|Selected) tests' (?:passed|failed) at")


class Result:
    def __init__(self, log):
        text = log.read_text(encoding="utf-8", errors="replace")
        self.text = text
        # Xcode writes this list when the app has ended, so no line of the app stands in it.
        lines = text.rpartition("\nFailing tests:\n")[2].split("\n\n")[0].splitlines() if "\nFailing tests:\n" in text else []
        found = [re.fullmatch(r"\s*(\w+)\.(\w+)(?:\(.*\))?", line) for line in lines]
        crashes = list(CRASH.finditer(text))
        self.is_green = "** TEST EXECUTE SUCCEEDED" in text and not crashes
        self.red = sorted({match.group(1, 2) for match in found + crashes if match})
        self.classes = sorted({name for name, _ in self.red})
        # After the last crash the rest of the tests must have run too.
        self.is_complete = all(found) and bool(END.search(text, crashes[-1].end() if crashes else 0))


def run(name, tests):
    folder = pathlib.Path(os.environ["RUNNER_TEMP"])
    app = os.environ["APP"]
    log = folder / "output" / f"{name}.log"
    command = [
        "xcodebuild", "test-without-building",
        "-workspace", "Canvas.xcworkspace",
        "-scheme", app,
        *(["-testPlan", "CoreTests"] if app == "Core" else []),
        "-destination", f"platform=iOS Simulator,id={os.environ['SIMULATOR_ID']}",
        "-derivedDataPath", str(folder / "derived-data"),
        "-resultBundlePath", str(folder / "output" / f"{name}.xcresult"),
        *(f"-only-testing:{test}" for test in tests),
    ]
    with log.open("wb") as file, subprocess.Popen(command, stdout=subprocess.PIPE, stderr=subprocess.STDOUT) as process:
        for line in process.stdout:
            file.write(line)
            text = line.decode("utf-8", "replace").rstrip("\n")
            if SHOWN.search(text):
                print(text, flush=True)
    return Result(log)


def show(title, tests, level="warning"):
    if not tests:
        return
    print(f"\n{title} ({len(tests)}):", *(f"  {name}.{test}" for name, test in tests), sep="\n", flush=True)
    # The same on the page of the run.
    print(f"::{level}::{title}: {', '.join(f'{name}.{test}' for name, test in tests)}", flush=True)


def fail(reason):
    print(f"::error::{reason}")
    return 1


def main():
    target = os.environ["TARGET"]
    only = os.environ.get("ONLY", "").split()
    first = run("test", [f"{target}/{name}" for name in only] or [target])
    if first.is_green:
        return 0
    if only:
        return 1
    show("RED IN THE FULL RUN", first.red)
    if not first.is_complete or not first.red:
        return fail("The full run did not come to its end, or it does not say which test is red. No second run.")
    if len(first.classes) > MOST_CLASSES:
        return fail(f"{len(first.classes)} classes are red. That is no load. No second run.")

    print(f"\nThe red classes run again, alone: {', '.join(first.classes)}", flush=True)
    second = run("test-alone", [f"{target}/{name}" for name in first.classes])
    # Without this, a class that did not run would count as green.
    missing = [name for name in first.classes if f"Test Suite '{name}' " not in second.text]
    if not second.is_complete or missing or second.is_green == bool(second.red):
        show("RED ALONE TOO", second.red, "error")
        return fail(f"The second run did not come to its end, so it proves nothing. Not run: {', '.join(missing) or 'not known'}")
    show("RED UNDER LOAD, GREEN ALONE", [test for test in first.red if test not in second.red])
    show("RED ALONE TOO", second.red, "error")
    return 0 if second.is_green else 1


if __name__ == "__main__":
    sys.exit(main())

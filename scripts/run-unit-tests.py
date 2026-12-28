#!/usr/bin/env python3
"""run-unit-tests.py : runs the unit tests that unit-tests.yml has built. The place of the logs, the simulator, the scheme and the test
target come from the environment of the workflow.

A full run starts hundreds of web processes, and on iOS 27 some of them need more than a minute to start on a GitHub Mac. Tests that wait
for a web page or for a free thread then turn red, and longer limits of time would hide real faults. So after a red full run, the red
classes run one more time, alone. The run is red only if a test is red alone too. Both results stay in the log: a test that is often
red under load needs a repair as well.

There is no second run when that would hide something: after a run with chosen classes, with more than 15 red classes, or if the first run
did not come to its end.

A full run of Core is divided into parts, one for each Mac. In one process it needed about 50 minutes: XCTest keeps each test until the end,
so the process gets slower and slower. The parts come from the names of the classes in the code, which all Macs read from the same commit.
The last part runs all that the others leave out, and not a list. So a class that is not found here still runs, one time.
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
# A class at the start of a line, with a test before the next one. The names in Xcode are the same.
CLASS = re.compile(r"^(?:@\w+(?:\([^)\n]*\))? +)*(?:(?:final|public|open|private|fileprivate) +)*class +(\w+)", re.M)
TEST = re.compile(r"^\s*(?:@\w+ +)*(?:override +)?func test\w*\(\)", re.M)
# A text can hold the signs of a comment, for example an address or "*/*". So a text is found first, and it stays.
COMMENT = re.compile(r'"""[\s\S]*?"""|"(?:\\.|[^"\\\n])*"|(//[^\n]*|/\*[\s\S]*?\*/)')
# Two signs, because the app can break one of the lines: the end of all, and the end of the bundle just before it.
END = re.compile(r"Test Suite '(?:(?:All|Selected) tests|\w+\.xctest)' (?:passed|failed) at")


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


def classes_in(folder):
    """The classes with a test. A class whose tests all stand in comments has none, and Xcode does not run it."""
    names = set()
    for file in pathlib.Path(folder).rglob("*.swift"):
        text = COMMENT.sub(lambda found: " " if found[1] else found[0], file.read_text(encoding="utf-8"))
        starts = list(CLASS.finditer(text))
        ends = [start.start() for start in starts[1:]] + [len(text)]
        names |= {start[1] for start, end in zip(starts, ends) if TEST.search(text, start.end(), end)}
    return sorted(names)


def divide(names, part, count):
    """The classes to run and those to leave out, for one part of `count`. An empty first list means all the others."""
    # Slow classes often stand together, so each part takes every third one.
    own = names[part - 1::count]
    return (own, []) if part < count else ([], [name for name in names if name not in own])


def run(name, tests, skipped=()):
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
        *(f"-skip-testing:{test}" for test in skipped),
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
    part, count = int(os.environ.get("PART") or 1), int(os.environ.get("PARTS") or 1)
    chosen, skipped = only, []
    if count > 1:
        if only or not 1 <= part <= count:
            return fail("Chosen classes run in one part, and a part has a number from 1 on.")
        names = classes_in(f"{os.environ['APP']}/{target}")
        if len(names) < count:
            return fail(f"Only {len(names)} test classes found in the code, so there is nothing to divide.")
        chosen, skipped = divide(names, part, count)
        print(f"PART {part} OF {count}: {len(chosen) or len(names) - len(skipped)} of {len(names)} classes", flush=True)
    first = run("test", [f"{target}/{name}" for name in chosen] or [target], [f"{target}/{name}" for name in skipped])
    if chosen or skipped:
        # Xcode says nothing about a class that it does not know. The app writes into the same log and can break a line, so a class has two
        # signs: its own line and those of its tests.
        ran = set(re.findall(r"Test Suite '(\w+)' |Test Case '-\[\w+\.(\w+) ", first.text))
        ran = {name for names_in_line in ran for name in names_in_line}
        # A chosen name can also be one test of a class.
        missing = [name for name in chosen or sorted(set(names) - set(skipped)) if name.split("/")[0] not in ran]
        extra = [name for name in skipped if name in ran]
        if (first.is_complete or first.is_green) and (missing or extra):
            return fail(f"Not the right classes. Not run: {', '.join(missing) or 'none'}. Should run elsewhere: {', '.join(extra) or 'none'}")
    if first.is_green:
        return 0 if first.is_complete else fail("Xcode calls the run green, but it did not come to its end, so it proves nothing. Start it again.")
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

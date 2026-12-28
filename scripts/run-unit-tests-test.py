#!/usr/bin/env python3
"""Tests of run-unit-tests.py, with a stand-in for xcodebuild. Run: python3 scripts/run-unit-tests-test.py"""
import contextlib
import importlib.util
import io
import os
import pathlib
import subprocess
import sys
import tempfile
import unittest
from unittest import mock

HERE = os.path.dirname(os.path.abspath(__file__))
spec = importlib.util.spec_from_file_location("run_unit_tests", f"{HERE}/run-unit-tests.py")
script = importlib.util.module_from_spec(spec)
spec.loader.exec_module(script)

# Runs what the real one would run, from the list in ALL_CLASSES. A class in RED is red as long as it does not run alone.
XCODEBUILD = f"""#!{sys.executable}
import os, sys
named = lambda word: {{(a.split(":", 1)[1] + "/" + a.split(":", 1)[1]).split("/")[1] for a in sys.argv if a.startswith(word)}}
only, skipped = named("-only-testing:"), named("-skip-testing:")
every, red = os.environ["ALL_CLASSES"].split(), os.environ.get("RED", "").split()
ran = [name for name in every if ("CoreTests" in only or name in only) and name not in skipped]
print(*(f"Test Suite '{{name}}' started at now" for name in ran), sep="\\n")
# The app writes into the same log, and that can break a line.
print("Test Suite 'Selected te" + "app text\\nsts' passed at now" if "BROKEN" in os.environ else "Test Suite 'Selected tests' passed at now")
bad = [name for name in ran if name in red and "test-alone" not in " ".join(sys.argv)]
if bad:
    print("\\nFailing tests:", *(f"\\t{{name}}.test_one()" for name in bad), sep="\\n")
print("\\n** TEST EXECUTE " + ("FAILED **" if bad else "SUCCEEDED **"))
"""


class RunUnitTestsTest(unittest.TestCase):

    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.root = pathlib.Path(folder.name)
        for name in ("output", "bin", "Core/CoreTests/Features"):
            (self.root / name).mkdir(parents=True)
        (self.root / "bin/xcodebuild").write_text(XCODEBUILD)
        (self.root / "bin/xcodebuild").chmod(0o755)
        self.addCleanup(os.chdir, os.getcwd())
        os.chdir(self.root)

    def write(self, names):
        for name in names:
            (self.root / f"Core/CoreTests/Features/{name}.swift").write_text(f"final class {name}: CoreTestCase {{\n    func test_one() {{}}\n}}\n")

    def main(self, every, **values):
        values = {"RUNNER_TEMP": str(self.root), "APP": "Core", "TARGET": "CoreTests", "SIMULATOR_ID": "1", "ALL_CLASSES": " ".join(every),
                  "PATH": f"{self.root}/bin", **values}
        with mock.patch.dict(os.environ, values), contextlib.redirect_stdout(io.StringIO()) as output:
            code = script.main()
        self.output = output.getvalue()
        self.ran = [line.split("'")[1] for line in (self.root / "output/test.log").read_text().splitlines() if line.endswith("' started at now")]
        return code

    def test_finds_the_classes_that_have_tests(self):
        (self.root / "Core/CoreTests/A.swift").write_text("""
class HelperOfTests {}
@MainActor final class OneTests: CoreTestCase {
    private class InnerTests {}
    func testOld() {}
}
class TwoTests: XCTestCase {
    @MainActor func test_new() async throws {}
    override func setUp() {}
}
// class ThreeTests: XCTestCase { func test_no() {}
private final class Mock { func tested() {} }
""")
        # A test that waits (`async`) has the same start.
        self.assertEqual(script.classes_in("Core/CoreTests"), ["OneTests", "TwoTests"])

    def test_leaves_out_a_class_whose_tests_are_comments(self):
        (self.root / "Core/CoreTests/A.swift").write_text("""
class BlockTests: CoreTestCase {
    /*
    func testLayout() {}
    */
}
class LineTests: CoreTestCase {
    // func test_one() {}
}
/* class OldTests: CoreTestCase {
    func test_one() {}
} */
class TextTests: CoreTestCase {
    let accept = "*/*", address = "https://example.com/*", quote = "a \\" /* b"
    func test_one() {} // the only one
}
class LongTextTests: CoreTestCase {
    let text = \"\"\"
        /* "not a comment"
        \"\"\"
    func test_one() {}
}
""")
        self.assertEqual(script.classes_in("Core/CoreTests"), ["LongTextTests", "TextTests"])

    def test_a_class_without_a_test_does_not_make_its_part_red(self):
        names = [f"A{number}Tests" for number in range(6)]
        self.write(names)
        (self.root / "Core/CoreTests/A.swift").write_text("class A00Tests: CoreTestCase {\n    /* func testLayout() {} */\n}\n")
        self.assertEqual([self.main(names, PART=part, PARTS="3") for part in "123"], [0, 0, 0])

    def test_each_class_is_in_one_part(self):
        for count in (1, 2, 3, 4):
            names = [f"A{number}Tests" for number in range(10)]
            every = names + ["NotFoundTests"]
            ran = []
            for part in range(1, count + 1):
                own, others = script.divide(names, part, count)
                ran += own or [name for name in every if name not in others]
            self.assertEqual(sorted(ran), sorted(every))

    def test_three_parts_run_all_and_also_a_class_that_is_not_found(self):
        names = [f"A{number}Tests" for number in range(8)]
        self.write(names)
        ran = []
        for part in "123":
            self.assertEqual(self.main(names + ["NotFoundTests"], PART=part, PARTS="3"), 0)
            self.assertIn(f"PART {part} OF 3: ", self.output)
            ran.append(self.ran)
        self.assertEqual(sorted(sum(ran, [])), sorted(names + ["NotFoundTests"]))
        self.assertEqual([len(part) for part in ran], [3, 3, 3])

    def test_a_class_that_xcode_does_not_know_makes_its_part_red(self):
        names = [f"A{number}Tests" for number in range(6)]
        self.write(names)
        codes = [self.main(names[1:], PART=part, PARTS="3") for part in "123"]
        self.assertEqual(codes, [1, 0, 0])

    def test_a_missing_class_is_red_also_when_the_end_of_the_run_cannot_be_read(self):
        names = [f"A{number}Tests" for number in range(6)]
        self.write(names)
        self.assertEqual([self.main(names[1:], PART=part, PARTS="3", BROKEN="1") for part in "123"], [1, 1, 1])
        self.assertEqual(self.main(names[1:], PART="1", PARTS="3", BROKEN="1"), 1)
        self.assertIn("Not run: A0Tests", self.output)

    def test_no_run_is_green_without_its_end(self):
        self.write(["OneTests"])
        for only in ("", "OneTests"):
            self.assertEqual(self.main(["OneTests"], ONLY=only), 0)
            self.assertEqual(self.main(["OneTests"], ONLY=only, BROKEN="1"), 1)
            self.assertIn("did not come to its end", self.output)

    def test_a_chosen_class_that_does_not_run_is_red(self):
        self.write(["OneTests", "TwoTests"])
        for only in ("OneTests TwoTest", "TwoTest"):
            self.assertEqual(self.main(["OneTests", "TwoTests"], ONLY=only), 1)
            self.assertIn("Not run: TwoTest", self.output)
        # One test of a class
        self.assertEqual(self.main(["OneTests", "TwoTests"], ONLY="TwoTests/test_one"), 0)

    def test_one_part_works_as_before(self):
        self.write(["OneTests", "TwoTests"])
        self.assertEqual(self.main(["OneTests", "TwoTests"]), 0)
        self.assertEqual(self.ran, ["OneTests", "TwoTests"])
        self.assertEqual(self.main(["OneTests", "TwoTests"], ONLY="TwoTests", PART="1", PARTS="1"), 0)
        self.assertEqual(self.ran, ["TwoTests"])

    def test_a_red_class_runs_again_alone_in_its_part(self):
        names = [f"A{number}Tests" for number in range(6)]
        self.write(names)
        self.assertEqual(self.main(names, PART="3", PARTS="3", RED="A2Tests"), 0)
        self.assertIn("RED UNDER LOAD, GREEN ALONE (1)", self.output)
        self.assertEqual(self.main(names, ONLY="A2Tests", RED="A2Tests"), 1)

    def test_stops_when_the_parts_make_no_sense(self):
        self.write(["OneTests", "TwoTests"])
        for values in ({"PART": "1"}, {"PART": "4"}, {"PART": "1", "ONLY": "OneTests"}):
            with mock.patch.dict(os.environ, {"APP": "Core", "TARGET": "CoreTests", "PARTS": "3", "ONLY": "", **values}), \
                    contextlib.redirect_stdout(io.StringIO()):
                self.assertEqual(script.main(), 1)


if __name__ == "__main__":
    unittest.main()

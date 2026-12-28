#!/usr/bin/env python3
"""dress-app-test.py : a wrong word in the settings of a school must stop dress-app.py before it changes the app."""
import contextlib
import importlib.util
import io
import os
import re
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
spec = importlib.util.spec_from_file_location("dress_app", f"{HERE}/dress-app.py")
dress_app = importlib.util.module_from_spec(spec)
spec.loader.exec_module(dress_app)

LOGIN = {"host": "school.example.com", "clientID": "some id", "clientSecret": "some value", "source": "https://example.com/source"}


class CheckLogin(unittest.TestCase):

    def check(self, login=None, **others):
        output = io.StringIO()
        with contextlib.redirect_stdout(output):
            dress_app.check_login({"name": "Some School", "login": {**LOGIN, **(login or {})}, **others})
        return output.getvalue().strip()

    def stops(self, text, login=None, **others):
        with self.assertRaises(SystemExit) as stop:
            self.check(login, **others)
        self.assertIn(text, str(stop.exception))
        self.assertNotIn("some value", str(stop.exception))

    def test_says_what_the_app_will_show(self):
        self.assertEqual(self.check(), "pupils: yes, call home: yes, support: none")
        self.assertEqual(self.check({"pupils": False}), "pupils: no, call home: no, support: none")
        self.assertEqual(self.check({"pupils": False, "callHome": True, "support": "support@example.com"}),
                         "pupils: no, call home: yes, support: set")

    def test_warns_without_the_address_of_the_source(self):
        self.assertIn("WARNING: no 'source'", self.check({"source": None}))
        for value in ("", "some text", "http://example.com/source", 1):
            self.stops("'source' must be an https address", {"source": value})

    def test_takes_an_address_of_the_source_with_a_place_for_the_version(self):
        self.assertNotIn("WARNING", self.check({"source": "https://example.com/source/tree/v{version}"}))
        for word in ("{Version}", "{verson}", "{version"):
            self.stops("'source' can hold only {version}", {"source": f"https://example.com/source/tree/v{word}"})

    def test_stops_at_a_wrong_word(self):
        self.stops("'pupil' in 'login' is not known", {"pupil": False})
        self.stops("'callhome' in 'login' is not known", {"callhome": False})

    def test_stops_at_a_word_outside_login(self):
        self.stops("'pupils' must stand in 'login'", pupils=False)
        self.stops("'support' must stand in 'login'", support="support@example.com")
        self.stops("'pupil' is not known", pupil=False)

    def test_takes_each_word_outside_login_that_the_script_reads(self):
        self.check(version="1.2", build=42, crash_reports="some address", environment="some name")
        with open(f"{HERE}/dress-app.py") as f:
            self.assertEqual(set(re.findall(r'school(?:\["|\.get\(")(\w+)"', f.read())), dress_app.OUTSIDE)

    def test_stops_at_a_wrong_value(self):
        for value in ("false", 0, None):
            self.stops("'pupils' must be true or false", {"pupils": value})
        for value in ("", "some text", "support@example", "a b@example.com", 1):
            self.stops("'support' must be a mail address", {"support": value})

    def test_knows_each_word_that_the_app_reads(self):
        with open(f"{HERE}/../Core/Core/Features/Login/SchoolLogin.swift") as f:
            self.assertEqual(set(re.findall(r'values\?\["(\w+)"\]', f.read())), dress_app.LOGIN)


if __name__ == "__main__":
    unittest.main()

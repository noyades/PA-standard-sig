# scripts/test_orcid_verify.py
"""Offline tests for orcid_verify. Run: python scripts/test_orcid_verify.py

The Crossref and ORCID responses are faked, so these run without a network.
ORCID's documented test record, 0000-0002-1825-0097, is used as the iD.
"""

import os
import sys
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import orcid_verify as ov  # noqa: E402

GOOD = "0000-0002-1825-0097"
DOI = "10.1109/MSSC.2026.3724620"


def fake_fetch(crossref_orcids, github_urls):
    def fetch(url, accept="application/json"):
        if "crossref" in url:
            return {"message": {"author": [
                {"given": "A", "family": "B", "ORCID": f"https://orcid.org/{o}"} if o else
                {"given": "C", "family": "D"} for o in crossref_orcids]}}
        if "orcid.org" in url:
            return {"researcher-url": [{"url": {"value": u}} for u in github_urls]}
        raise AssertionError(url)
    return fetch


class OrcidVerifyTest(unittest.TestCase):
    def test_checksum(self):
        self.assertTrue(ov.orcid_checksum_ok(GOOD))
        self.assertTrue(ov.orcid_checksum_ok("0000-0002-1694-233X"))
        self.assertFalse(ov.orcid_checksum_ok("0000-0002-1825-0098"))

    def test_normalize(self):
        self.assertEqual(ov.normalize_orcid(f"https://orcid.org/{GOOD}"), GOOD)
        self.assertIsNone(ov.normalize_orcid("1234"))
        self.assertEqual(ov.normalize_github("https://github.com/Octo-Cat/"), "octo-cat")
        self.assertEqual(ov.normalize_github("@octocat"), "octocat")
        self.assertIsNone(ov.normalize_github("https://github.com/octocat/repo"))

    def test_verified(self):
        r = ov.verify(GOOD, DOI, "OctoCat",
                      fake_fetch([GOOD, None], ["https://github.com/octocat"]))
        self.assertEqual(r["status"], "verified", r["reasons"])

    def test_not_an_author(self):
        r = ov.verify(GOOD, DOI, "octocat",
                      fake_fetch(["0000-0003-0863-4182"], ["https://github.com/octocat"]))
        self.assertEqual(r["status"], "unverified")
        self.assertFalse(r["checks"]["authorOnPaper"])

    def test_paper_without_orcids(self):
        r = ov.verify(GOOD, DOI, "octocat", fake_fetch([None, None], ["https://github.com/octocat"]))
        self.assertEqual(r["status"], "unverified")
        self.assertIn("no ORCID iDs", " ".join(r["reasons"]))

    def test_github_not_linked(self):
        r = ov.verify(GOOD, DOI, "octocat", fake_fetch([GOOD], ["https://github.com/someoneelse"]))
        self.assertEqual(r["status"], "unverified")
        self.assertFalse(r["checks"]["githubLinked"])

    def test_no_github_user(self):
        r = ov.verify(GOOD, DOI, None, fake_fetch([GOOD], ["https://github.com/octocat"]))
        self.assertEqual(r["status"], "unverified")

    def test_bad_checksum_short_circuits(self):
        def boom(url, accept=None):
            raise AssertionError("should not fetch")
        r = ov.verify("0000-0002-1825-0098", DOI, "octocat", boom)
        self.assertEqual(r["status"], "unverified")
        self.assertFalse(r["checks"]["orcidValid"])


if __name__ == "__main__":
    unittest.main()

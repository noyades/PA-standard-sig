# scripts/orcid_verify.py
"""Check that a contributor is an author of the paper they link a waveform to.

A contributed waveform can carry a cross-reference to a PA paper in the Hua
Wang PA survey. That link says "this is the waveform this PA was measured
with", so it should come from someone who can say so: an author of the paper.
This module checks that from public records, with no server and no login:

1. The ORCID iD is well formed and its check digit is right (ISO 7064 11,2).
2. Crossref lists that ORCID iD among the authors of the paper's DOI.
3. The ORCID record lists the GitHub account that opened the contribution
   issue among its websites. ORCID records are edited only by their owner, so
   this ties the GitHub account to the ORCID iD. The maintainer passes the
   account name from the issue itself (``--github-user``), so the contributor
   cannot simply declare it.

All three must hold for ``status == "verified"``. Anything else is
``"unverified"`` with the reasons listed, and ingest_submission.py decides
what to do with it.

Many older papers carry no ORCID iDs in Crossref. Then step 2 cannot pass, and
the maintainer has to verify by other means (for example a reply from the
corresponding author's institutional address listed in the paper) and record
that with ``--survey-verified-manually``.

Only the paper's DOI and the contributor's ORCID iD are sent, to
api.crossref.org and pub.orcid.org respectively.
"""

import datetime
import json
import re
import urllib.error
import urllib.parse
import urllib.request

ORCID_RE = re.compile(r"^(\d{4})-(\d{4})-(\d{4})-(\d{3}[\dX])$")
CROSSREF_WORK = "https://api.crossref.org/works/{doi}"
ORCID_URLS = "https://pub.orcid.org/v3.0/{orcid}/researcher-urls"
USER_AGENT = "PA-standard-sig-ingest/1.0 (+https://github.com/noyades/PA-standard-sig)"
TIMEOUT_S = 20


def normalize_orcid(value):
    """Bare 0000-0000-0000-000X form from a bare iD or an orcid.org URL."""
    if not value:
        return None
    text = str(value).strip().upper()
    text = re.sub(r"^HTTPS?://(WWW\.)?ORCID\.ORG/", "", text)
    return text if ORCID_RE.match(text) else None


def orcid_checksum_ok(orcid):
    """ISO 7064 MOD 11-2 check digit, as ORCID defines it."""
    digits = orcid.replace("-", "")
    total = 0
    for ch in digits[:-1]:
        total = (total + int(ch)) * 2
    check = (12 - total % 11) % 11
    expected = "X" if check == 10 else str(check)
    return digits[-1] == expected


def normalize_github(value):
    """Lower-case GitHub login from a login, @login or profile URL."""
    if not value:
        return None
    text = str(value).strip().lstrip("@")
    m = re.match(r"^(?:https?://)?(?:www\.)?github\.com/([A-Za-z0-9-]+)/?$", text, re.I)
    if m:
        text = m.group(1)
    return text.lower() if re.match(r"^[A-Za-z0-9-]{1,39}$", text) else None


def _get_json(url, accept="application/json"):
    req = urllib.request.Request(url, headers={"Accept": accept, "User-Agent": USER_AGENT})
    with urllib.request.urlopen(req, timeout=TIMEOUT_S) as resp:
        return json.load(resp)


def crossref_author_orcids(doi, fetch=_get_json):
    """ORCID iDs Crossref lists for the DOI's authors, plus the author count."""
    data = fetch(CROSSREF_WORK.format(doi=urllib.parse.quote(doi, safe="/")))
    authors = data.get("message", {}).get("author", []) or []
    orcids = {normalize_orcid(a.get("ORCID")) for a in authors}
    orcids.discard(None)
    return orcids, len(authors)


def orcid_github_logins(orcid, fetch=_get_json):
    """GitHub logins linked from the websites section of an ORCID record."""
    data = fetch(ORCID_URLS.format(orcid=orcid), accept="application/json")
    logins = set()
    for item in data.get("researcher-url", []) or []:
        url = ((item.get("url") or {}).get("value")) or ""
        login = normalize_github(url) if "github.com" in url.lower() else None
        if login:
            logins.add(login)
    return logins


def verify(orcid, doi, github_user, fetch=_get_json):
    """Return a verification record for a survey cross-reference.

    The record is stored with the catalog entry, so it says what was checked,
    when, and why it failed if it did.
    """
    result = {
        "status": "unverified",
        "method": "orcid",
        "orcid": None,
        "doi": doi,
        "githubUser": normalize_github(github_user),
        "checkedAt": datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
        "checks": {"orcidValid": False, "authorOnPaper": False, "githubLinked": False},
        "reasons": [],
    }

    norm = normalize_orcid(orcid)
    if not norm:
        result["reasons"].append(f"ORCID iD {orcid!r} is missing or not in 0000-0000-0000-000X form.")
        return result
    result["orcid"] = norm
    if not orcid_checksum_ok(norm):
        result["reasons"].append(f"ORCID iD {norm} fails its check digit; it is mistyped.")
        return result
    result["checks"]["orcidValid"] = True

    if not doi:
        result["reasons"].append("No paper DOI was given, so authorship cannot be checked.")
    else:
        try:
            orcids, n_authors = crossref_author_orcids(doi, fetch)
            if norm in orcids:
                result["checks"]["authorOnPaper"] = True
            elif not orcids:
                result["reasons"].append(
                    f"Crossref lists no ORCID iDs for the {n_authors} authors of {doi}; "
                    "authorship has to be confirmed by other means.")
            else:
                result["reasons"].append(
                    f"{norm} is not among the {len(orcids)} ORCID iDs Crossref lists for {doi}.")
        except (urllib.error.URLError, OSError, ValueError) as exc:
            result["reasons"].append(f"Could not read Crossref for {doi}: {exc}")

    if not result["githubUser"]:
        result["reasons"].append(
            "No GitHub account was given (--github-user, the account that opened the issue).")
    else:
        try:
            logins = orcid_github_logins(norm, fetch)
            if result["githubUser"] in logins:
                result["checks"]["githubLinked"] = True
            else:
                listed = ", ".join(sorted(logins)) or "none"
                result["reasons"].append(
                    f"The ORCID record for {norm} does not list github.com/{result['githubUser']} "
                    f"among its websites (GitHub accounts listed: {listed}). The contributor can "
                    "add it under Websites & social links on their ORCID record.")
        except (urllib.error.URLError, OSError, ValueError) as exc:
            result["reasons"].append(f"Could not read the ORCID record for {norm}: {exc}")

    if all(result["checks"].values()):
        result["status"] = "verified"
    return result


def manual(note, orcid=None, doi=None):
    """Verification record for a maintainer's out-of-band check."""
    return {
        "status": "verified-manually",
        "method": "manual",
        "orcid": normalize_orcid(orcid),
        "doi": doi,
        "checkedAt": datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
        "note": note,
    }

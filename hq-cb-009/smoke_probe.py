#!/usr/bin/env python3
"""Bounded synthetic AIT smoke check with diagnostics that never print bodies."""

import hashlib
import json
import re
import sys
import time
import urllib.error
import urllib.parse
import urllib.request

EXPECTED_HOST = "lioness-weekly-save-test.apps-d8e.workers.dev"
EXPECTED_PATH = "/__hq_cb_009_health"
EXPECTED_BODY = b"HQ-CB-009 synthetic smoke passed\n"
MAX_BODY_BYTES = 4096
MAX_ATTEMPTS = 5
TIMEOUT_SECONDS = 5
RETRY_INTERVAL_SECONDS = 3
SAFE_HEADERS = ("content-type", "cache-control", "age", "cf-cache-status", "cf-ray")


def _safe_part(value):
    return re.sub(r"[^A-Za-z0-9._~:/-]", "?", str(value))[:200]


def _safe_headers(headers):
    result = {}
    for name in SAFE_HEADERS:
        value = headers.get(name)
        if value is not None:
            clean = re.sub(r"[\x00-\x1f\x7f]", "?", str(value))
            result[name] = clean[:200]
    return result


def _read_once(url, opener):
    request = urllib.request.Request(
        url,
        headers={"Accept": "text/plain", "User-Agent": "HQ-CB-009-synthetic-smoke/1"},
        method="GET",
    )
    response = None
    try:
        response = opener(request, timeout=TIMEOUT_SECONDS)
    except urllib.error.HTTPError as error_response:
        response = error_response
    except Exception as exc:  # Do not include arbitrary exception strings in logs.
        return {
            "http_status": None,
            "effective_host": None,
            "effective_path": None,
            "safe_headers": {},
            "body_bytes": 0,
            "body_sha256": hashlib.sha256(b"").hexdigest(),
            "body_truncated": False,
            "marker_match": False,
            "transport_error": type(exc).__name__,
        }

    try:
        status = getattr(response, "status", None) or getattr(response, "code", None)
        effective_url = response.geturl()
        parsed = urllib.parse.urlsplit(effective_url)
        host = _safe_part(parsed.hostname or "").lower()
        path = _safe_part(parsed.path or "/")
        headers = _safe_headers(response.headers)
        body = response.read(MAX_BODY_BYTES + 1)
    except Exception as exc:
        return {
            "http_status": None,
            "effective_host": None,
            "effective_path": None,
            "safe_headers": {},
            "body_bytes": 0,
            "body_sha256": hashlib.sha256(b"").hexdigest(),
            "body_truncated": False,
            "marker_match": False,
            "transport_error": type(exc).__name__,
        }
    finally:
        close = getattr(response, "close", None)
        if close:
            close()

    truncated = len(body) > MAX_BODY_BYTES
    bounded_body = body[:MAX_BODY_BYTES]
    exact_route = host == EXPECTED_HOST and path == EXPECTED_PATH
    marker_match = (
        status == 200
        and exact_route
        and not truncated
        and bounded_body == EXPECTED_BODY
    )
    return {
        "http_status": status,
        "effective_host": host,
        "effective_path": path,
        "safe_headers": headers,
        "body_bytes": len(bounded_body),
        "body_sha256": hashlib.sha256(bounded_body).hexdigest(),
        "body_truncated": truncated,
        "marker_match": marker_match,
    }


def probe(url, opener=urllib.request.urlopen, sleep=time.sleep, attempts=MAX_ATTEMPTS, output=sys.stdout):
    """Try the harmless fixed marker endpoint a bounded number of times."""
    success = False
    for attempt in range(1, attempts + 1):
        diagnostic = _read_once(url, opener)
        diagnostic["attempt"] = attempt
        print(json.dumps(diagnostic, sort_keys=True, separators=(",", ":")), file=output)
        if diagnostic["marker_match"]:
            success = True
            break
        if attempt < attempts:
            sleep(RETRY_INTERVAL_SECONDS)
    return success


if __name__ == "__main__":
    if len(sys.argv) != 2:
        print("Usage: smoke_probe.py URL", file=sys.stderr)
        raise SystemExit(2)
    try:
        passed = probe(sys.argv[1])
    except Exception as exc:
        # Never print exception text, which may contain the full URL.
        print(json.dumps({"probe_error": type(exc).__name__}, sort_keys=True))
        passed = False
    raise SystemExit(0 if passed else 1)

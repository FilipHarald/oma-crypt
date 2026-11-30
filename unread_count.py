#!/usr/bin/python3
"""Print the unread count of crypt's unified Inbox as {"count", "capped", "syncing"}.

Asks the profile's background service (`inbox --serve`) over its loopback API,
authenticated with the bearer secret from its registration file. The answer
comes from the local database: no mail server is contacted.

Exit codes: 0 ok, 3 the service is not running, 1 any other failure.
"""
import json
import os
import re
import sys
import urllib.error
import urllib.request

REGISTRATION_LIMIT = 4_096
ANSWER_LIMIT = 4 * 1024 * 1024
TIMEOUT_SECONDS = 5
CAP = 100


class NotRunning(Exception):
    pass


def registration():
    data_home = os.environ.get("XDG_DATA_HOME") or os.path.join(os.environ["HOME"], ".local", "share")
    path = os.path.join(data_home, "ly.anoma.inbox", "profile", "service.json")
    try:
        with open(path, "rb") as f:
            raw = f.read(REGISTRATION_LIMIT + 1)
    except FileNotFoundError:
        raise NotRunning
    if len(raw) > REGISTRATION_LIMIT:
        raise RuntimeError("registration too large")
    reg = json.loads(raw)
    url, secret = reg.get("url"), reg.get("secret")
    # Only ever talk to loopback, with a well-formed secret.
    if not isinstance(url, str) or not re.fullmatch(r"http://127\.0\.0\.1:[0-9]{1,5}", url):
        raise RuntimeError("unexpected service url")
    if not isinstance(secret, str) or not re.fullmatch(r"[A-Za-z0-9_-]{20,128}", secret):
        raise RuntimeError("unexpected service secret")
    return url, secret


def count_of(value):
    if isinstance(value, dict) and isinstance(value.get("unread"), int) and value["unread"] >= 0:
        return value["unread"]
    return None


def main():
    url, secret = registration()
    request = urllib.request.Request(
        url + "/api/command", data=b'{"command":"Directory"}', method="POST",
        headers={"Authorization": "Bearer " + secret, "Content-Type": "application/json"})
    opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
    try:
        with opener.open(request, timeout=TIMEOUT_SECONDS) as response:
            body = response.read(ANSWER_LIMIT + 1)
    except (ConnectionRefusedError, urllib.error.URLError) as error:
        # A registration left behind by a service that is gone.
        if isinstance(error, ConnectionRefusedError) or isinstance(getattr(error, "reason", None), ConnectionRefusedError):
            raise NotRunning
        raise
    if len(body) > ANSWER_LIMIT:
        raise RuntimeError("answer too large")
    directory = json.loads(body)["answer"]["Directory"]
    # Inbox's own count, as the app shows it: it follows marking read at once.
    # (`provider_inbox` is the server's figure from the start of a first sync,
    # a snapshot that ignores everything done since, so it is not used.)
    unread = count_of(directory.get("inbox"))
    if unread is None:
        raise RuntimeError("no inbox count")
    syncing = any(
        isinstance(a, dict) and isinstance(a.get("sync"), dict) and "Syncing" in a["sync"]
        for a in directory.get("accounts") or [])
    print(json.dumps({"count": min(unread, CAP), "capped": unread >= CAP, "syncing": syncing},
                     separators=(",", ":")))


if __name__ == "__main__":
    try:
        main()
    except NotRunning:
        print("Inbox service is not running", file=sys.stderr)
        raise SystemExit(3)
    except Exception:
        print("unread count unavailable", file=sys.stderr)
        raise SystemExit(1)

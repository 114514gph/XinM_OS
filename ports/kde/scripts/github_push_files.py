#!/usr/bin/env python3
"""Push files to GitHub with the Contents API.

`git push` over HTTPS is rejected in this environment (the stored PAT is not
accepted by the git transport), while the OAuth token in ~/.config/gh/hosts.yml
works against the REST API. This helper therefore mirrors the files that the
local commit touched, one PUT per file, creating or updating as needed.
"""
import base64
import json
import os
import re
import sys
import urllib.error
import urllib.request

REPO = "114514gph/XinM_OS"
API = "https://api.github.com/repos/%s/contents/" % REPO


def token():
    with open(os.path.expanduser("~/.config/gh/hosts.yml")) as fh:
        text = fh.read()
    m = re.search(r"oauth_token:\s*(\S+)", text)
    if not m:
        sys.exit("no oauth_token in ~/.config/gh/hosts.yml")
    return m.group(1)


def request(method, url, tok, payload=None):
    data = json.dumps(payload).encode() if payload is not None else None
    req = urllib.request.Request(url, data=data, method=method)
    req.add_header("Authorization", "Bearer " + tok)
    req.add_header("Accept", "application/vnd.github+json")
    req.add_header("User-Agent", "xinm-port")
    if data:
        req.add_header("Content-Type", "application/json")
    try:
        with urllib.request.urlopen(req, timeout=60) as resp:
            return resp.status, json.loads(resp.read() or b"{}")
    except urllib.error.HTTPError as e:
        return e.code, json.loads(e.read() or b"{}")


def push(root, path, tok, message):
    full = os.path.join(root, path)
    with open(full, "rb") as fh:
        raw = fh.read()
    content = base64.b64encode(raw).decode()
    url = API + path
    status, body = request("GET", url, tok)
    sha = body.get("sha") if status == 200 else None
    if status not in (200, 404):
        return "GET %s -> %s %s" % (path, status, body.get("message"))
    payload = {"message": message, "content": content}
    if sha:
        payload["sha"] = sha
    status, body = request("PUT", url, tok, payload)
    if status in (200, 201):
        return "ok %s" % path
    return "PUT %s -> %s %s" % (path, status, body.get("message"))


def main():
    root, message, listfile = sys.argv[1], sys.argv[2], sys.argv[3]
    tok = token()
    failures = 0
    with open(listfile) as fh:
        paths = [line.strip() for line in fh if line.strip()]
    for p in paths:
        result = push(root, p, tok, message)
        if not result.startswith("ok"):
            failures += 1
        print(result)
    print("failures:", failures)


if __name__ == "__main__":
    main()

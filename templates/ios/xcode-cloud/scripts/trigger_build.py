#!/usr/bin/env python3
"""Start an Xcode Cloud build for a git tag via App Store Connect API."""

from __future__ import annotations

import json
import os
import sys
import urllib.error
import urllib.parse
import urllib.request
from typing import Any

from asc_jwt import make_token

API_BASE = "https://api.appstoreconnect.apple.com/v1"


def _request(
    method: str,
    url: str,
    token: str,
    body: dict[str, Any] | None = None,
) -> dict[str, Any]:
    data = None if body is None else json.dumps(body).encode("utf-8")
    req = urllib.request.Request(
        url,
        data=data,
        method=method,
        headers={
            "Authorization": f"Bearer {token}",
            "Content-Type": "application/json",
            "Accept": "application/json",
        },
    )
    try:
        with urllib.request.urlopen(req) as resp:
            raw = resp.read().decode("utf-8")
            return {} if not raw else json.loads(raw)
    except urllib.error.HTTPError as exc:
        detail = exc.read().decode("utf-8", errors="replace")
        raise RuntimeError(f"{method} {url} failed ({exc.code}): {detail}") from exc


def _get(token: str, path_or_url: str) -> dict[str, Any]:
    url = path_or_url if path_or_url.startswith("http") else f"{API_BASE}{path_or_url}"
    return _request("GET", url, token)


def _post(token: str, path: str, body: dict[str, Any]) -> dict[str, Any]:
    return _request("POST", f"{API_BASE}{path}", token, body)


def _is_tag_ref(attrs: dict[str, Any], git_tag: str) -> bool:
    if attrs.get("name") != git_tag:
        return False
    kind = attrs.get("kind")
    if kind is None:
        return False
    return str(kind).upper() == "TAG"


def _find_tag_ref_id(token: str, repo_id: str, git_tag: str) -> str | None:
    encoded_repo = urllib.parse.quote(repo_id, safe="")
    url: str | None = (
        f"{API_BASE}/scmRepositories/{encoded_repo}/gitReferences"
        f"?{urllib.parse.urlencode({'limit': 200})}"
    )
    while url:
        payload = _get(token, url)
        for item in payload.get("data", []):
            attrs = item.get("attributes", {})
            if _is_tag_ref(attrs, git_tag):
                ref_id = item.get("id")
                if ref_id:
                    return str(ref_id)
        next_link = payload.get("links", {}).get("next")
        url = str(next_link) if next_link else None
    return None


def main() -> int:
    try:
        workflow_id = os.environ["XCODE_CLOUD_WORKFLOW_ID"]
        git_tag = os.environ["GIT_TAG"]
        key_id = os.environ["ASC_KEY_ID"]
        issuer_id = os.environ["ASC_ISSUER_ID"]
        key_path = os.environ["ASC_KEY_PATH"]
    except KeyError as exc:
        print(f"Missing required environment variable: {exc.args[0]}", file=sys.stderr)
        return 1

    clean_build = os.environ.get("CLEAN_BUILD", "false").lower() == "true"

    token = make_token(key_id, issuer_id, key_path)

    try:
        workflow = _get(token, f"/ciWorkflows/{urllib.parse.quote(workflow_id, safe='')}")
        repo_id = workflow["data"]["relationships"]["repository"]["data"]["id"]

        ref_id = _find_tag_ref_id(token, repo_id, git_tag)
        if not ref_id:
            print(f"No git reference found for tag {git_tag}", file=sys.stderr)
            return 1

        body = {
            "data": {
                "type": "ciBuildRuns",
                "attributes": {"clean": clean_build},
                "relationships": {
                    "workflow": {"data": {"type": "ciWorkflows", "id": workflow_id}},
                    "sourceBranchOrTag": {
                        "data": {"type": "scmGitReferences", "id": ref_id}
                    },
                },
            }
        }
        result = _post(token, "/ciBuildRuns", body)
    except RuntimeError as exc:
        print(str(exc), file=sys.stderr)
        return 1
    except (KeyError, TypeError) as exc:
        print(f"Unexpected API response shape: {exc}", file=sys.stderr)
        return 1

    build_id = result["data"]["id"]
    print(f"Started ciBuildRun {build_id}")
    # ASC web URL pattern; adjust if Apple changes UI paths.
    print(f"https://appstoreconnect.apple.com/ci/builds/{build_id}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

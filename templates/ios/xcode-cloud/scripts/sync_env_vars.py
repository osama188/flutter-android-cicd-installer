#!/usr/bin/env python3
"""
Sync plaintext env vars to an Xcode Cloud workflow via Apple's private CI API.

Resolved CI API URL pattern (teamId resolved at runtime from the public ASC API):
  GET/PUT https://appstoreconnect.apple.com/ci/api/teams/{teamId}/products/{productId}/workflows-v15/{workflowId}

Team ID resolution (public App Store Connect API):
  1. GET /v1/ciWorkflows/{workflowId}?include=product — verify product relationship
  2. GET /v1/ciProducts/{productId}?include=bundleId — bundleId linkage
  3. GET /v1/bundleIds/{bundleId} — attributes.seedId is the CI API team segment

The private CI API is undocumented. ASC CLI uses web-session cookies; this script
attempts the same endpoints with an App Store Connect JWT. If auth fails, set
dart-define env vars manually in App Store Connect → Xcode Cloud.
"""

from __future__ import annotations

import json
import os
import sys
import urllib.error
import urllib.parse
import urllib.request
import uuid
from typing import Any

from asc_jwt import make_token

ASC_API_BASE = "https://api.appstoreconnect.apple.com/v1"
CI_API_BASE = "https://appstoreconnect.apple.com/ci/api"

_MANUAL_SYNC_HINT = (
    "If CI API sync fails, set dart-define env vars manually in "
    "App Store Connect → Xcode Cloud → Workflow → Environment, then open a "
    "follow-up to fix automated sync."
)


def _dart_define_keys_from_env() -> list[str]:
    raw = os.environ.get("XCODE_CLOUD_DART_DEFINE_KEYS", "").strip()
    if not raw:
        return []
    return [k.strip() for k in raw.split(",") if k.strip()]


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


def _asc_get(token: str, path: str) -> dict[str, Any]:
    return _request("GET", f"{ASC_API_BASE}{path}", token)


def _ci_workflow_url(team_id: str, product_id: str, workflow_id: str) -> str:
    team = urllib.parse.quote(team_id, safe="")
    product = urllib.parse.quote(product_id, safe="")
    workflow = urllib.parse.quote(workflow_id, safe="")
    return (
        f"{CI_API_BASE}/teams/{team}/products/{product}/"
        f"workflows-v15/{workflow}"
    )


def _included_by_type_id(
    payload: dict[str, Any], resource_type: str, resource_id: str
) -> dict[str, Any] | None:
    for item in payload.get("included", []):
        if item.get("type") == resource_type and item.get("id") == resource_id:
            return item
    return None


def resolve_team_id(token: str, workflow_id: str, product_id: str) -> str:
    """Resolve the CI API team segment via public ASC workflow/product metadata."""
    workflow = _asc_get(
        token,
        f"/ciWorkflows/{urllib.parse.quote(workflow_id, safe='')}?include=product",
    )
    workflow_data = workflow.get("data", {})
    product_rel = workflow_data.get("relationships", {}).get("product", {}).get("data")
    if not product_rel or not product_rel.get("id"):
        raise RuntimeError(
            f"Could not read product relationship for workflow {workflow_id}."
        )

    linked_product_id = product_rel["id"]
    if linked_product_id != product_id:
        raise RuntimeError(
            "Workflow product "
            f"{linked_product_id} does not match XCODE_CLOUD_PRODUCT_ID {product_id}."
        )

    product = _asc_get(
        token,
        f"/ciProducts/{urllib.parse.quote(product_id, safe='')}?include=bundleId",
    )
    bundle_rel = product.get("data", {}).get("relationships", {}).get("bundleId", {}).get(
        "data"
    )
    bundle_id = bundle_rel.get("id") if bundle_rel else None
    if not bundle_id:
        raise RuntimeError(
            f"Could not read bundleId relationship for product {product_id}. "
            + _MANUAL_SYNC_HINT
        )

    included_bundle = _included_by_type_id(product, "bundleIds", bundle_id)
    if included_bundle is not None:
        seed_id = included_bundle.get("attributes", {}).get("seedId")
        if not seed_id:
            raise RuntimeError(
                f"bundleId {bundle_id} has no seedId in included response. "
                + _MANUAL_SYNC_HINT
            )
        return str(seed_id)

    bundle = _asc_get(token, f"/bundleIds/{urllib.parse.quote(bundle_id, safe='')}")
    seed_id = bundle.get("data", {}).get("attributes", {}).get("seedId")
    if not seed_id:
        raise RuntimeError(
            f"bundleId {bundle_id} has no seedId. "
            + _MANUAL_SYNC_HINT
        )
    return str(seed_id)


def _upsert_env_var(content: dict[str, Any], name: str, value: str) -> None:
    env_vars: list[dict[str, Any]] = content.setdefault("environment_variables", [])
    for item in env_vars:
        if str(item.get("name", "")).casefold() == name.casefold():
            item["value"] = {"plaintext": value}
            return
    env_vars.append(
        {
            "id": str(uuid.uuid4()),
            "name": name,
            "value": {"plaintext": value},
        }
    )


def main() -> int:
    keys = _dart_define_keys_from_env()
    if not keys:
        print("No XCODE_CLOUD_DART_DEFINE_KEYS; nothing to sync.")
        return 0

    try:
        key_id = os.environ["ASC_KEY_ID"]
        issuer_id = os.environ["ASC_ISSUER_ID"]
        key_path = os.environ["ASC_KEY_PATH"]
        product_id = os.environ["XCODE_CLOUD_PRODUCT_ID"]
        workflow_id = os.environ["XCODE_CLOUD_WORKFLOW_ID"]
    except KeyError as exc:
        print(f"Missing required environment variable: {exc.args[0]}", file=sys.stderr)
        return 1

    values: dict[str, str] = {}
    for k in keys:
        v = os.environ.get(k, "")
        if not v:
            print(f"{k} must be non-empty.", file=sys.stderr)
            return 1
        values[k] = v

    token = make_token(key_id, issuer_id, key_path)

    try:
        team_id = resolve_team_id(token, workflow_id, product_id)
    except RuntimeError as exc:
        print(f"Team ID resolution failed: {exc}", file=sys.stderr)
        return 1

    workflow_url = _ci_workflow_url(team_id, product_id, workflow_id)

    try:
        workflow_full = _request("GET", workflow_url, token)
    except RuntimeError as exc:
        print(f"GET workflow failed: {exc}", file=sys.stderr)
        print(_MANUAL_SYNC_HINT, file=sys.stderr)
        return 1

    content = workflow_full.get("content")
    if not isinstance(content, dict):
        print(
            "GET workflow returned unexpected shape (expected object with 'content').",
            file=sys.stderr,
        )
        print(_MANUAL_SYNC_HINT, file=sys.stderr)
        return 1

    for name, value in values.items():
        _upsert_env_var(content, name, value)

    # PUT body is the unwrapped `content` object from GET (ASC CLI pattern).
    # Live validation deferred to first GHA run.
    try:
        _request("PUT", workflow_url, token, content)
    except RuntimeError as exc:
        print(f"PUT workflow env vars failed: {exc}", file=sys.stderr)
        print(_MANUAL_SYNC_HINT, file=sys.stderr)
        return 1

    print(f"Synced {', '.join(keys)} to Xcode Cloud workflow.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

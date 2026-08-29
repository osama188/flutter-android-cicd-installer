#!/usr/bin/env python3
"""Generate a short-lived App Store Connect API JWT."""

from __future__ import annotations

import sys
import time
from pathlib import Path

import jwt  # PyJWT with cryptography


def make_token(key_id: str, issuer_id: str, key_path: str, ttl_seconds: int = 1200) -> str:
    private_key = Path(key_path).read_text(encoding="utf-8")
    now = int(time.time())
    headers = {"alg": "ES256", "kid": key_id, "typ": "JWT"}
    payload = {
        "iss": issuer_id,
        "iat": now,
        "exp": now + ttl_seconds,
        "aud": "appstoreconnect-v1",
    }
    return jwt.encode(payload, private_key, algorithm="ES256", headers=headers)


if __name__ == "__main__":
    if len(sys.argv) != 4:
        print("usage: asc_jwt.py <key_id> <issuer_id> <path_to_p8>", file=sys.stderr)
        sys.exit(1)
    print(make_token(sys.argv[1], sys.argv[2], sys.argv[3]))

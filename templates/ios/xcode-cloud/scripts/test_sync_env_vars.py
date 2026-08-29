#!/usr/bin/env python3
"""Unit tests for sync_env_vars."""

from __future__ import annotations

import os
import unittest
from unittest.mock import patch

import sync_env_vars as mod


class DartDefineKeysFromEnvTests(unittest.TestCase):
    def test_empty_when_unset(self) -> None:
        with patch.dict(os.environ, {}, clear=True):
            self.assertEqual(mod._dart_define_keys_from_env(), [])

    def test_parses_comma_separated_keys(self) -> None:
        with patch.dict(
            os.environ,
            {"XCODE_CLOUD_DART_DEFINE_KEYS": "FOO, BAR ,BAZ"},
            clear=True,
        ):
            self.assertEqual(mod._dart_define_keys_from_env(), ["FOO", "BAR", "BAZ"])


class MainNoKeysTests(unittest.TestCase):
    def test_exits_zero_when_no_keys_configured(self) -> None:
        with patch.dict(os.environ, {}, clear=True):
            self.assertEqual(mod.main(), 0)


class ResolveTeamIdTests(unittest.TestCase):
    def test_missing_bundle_relationship_raises(self) -> None:
        with patch.object(
            mod,
            "_asc_get",
            side_effect=[
                {
                    "data": {
                        "relationships": {
                            "product": {"data": {"id": "prod-1"}},
                        }
                    }
                },
                {"data": {"relationships": {}}},
            ],
        ):
            with self.assertRaisesRegex(
                RuntimeError, r"Could not read bundleId relationship"
            ):
                mod.resolve_team_id("token", "wf-1", "prod-1")

    def test_missing_seed_id_in_included_raises(self) -> None:
        with patch.object(
            mod,
            "_asc_get",
            side_effect=[
                {
                    "data": {
                        "relationships": {
                            "product": {"data": {"id": "prod-1"}},
                        }
                    }
                },
                {
                    "data": {
                        "relationships": {
                            "bundleId": {"data": {"id": "bundle-1"}},
                        }
                    },
                    "included": [
                        {
                            "type": "bundleIds",
                            "id": "bundle-1",
                            "attributes": {},
                        }
                    ],
                },
            ],
        ):
            with self.assertRaisesRegex(
                RuntimeError, r"bundleId bundle-1 has no seedId in included response"
            ):
                mod.resolve_team_id("token", "wf-1", "prod-1")

    def test_missing_seed_id_from_get_raises(self) -> None:
        with patch.object(
            mod,
            "_asc_get",
            side_effect=[
                {
                    "data": {
                        "relationships": {
                            "product": {"data": {"id": "prod-1"}},
                        }
                    }
                },
                {
                    "data": {
                        "relationships": {
                            "bundleId": {"data": {"id": "bundle-1"}},
                        }
                    },
                },
                {"data": {"attributes": {}}},
            ],
        ):
            with self.assertRaisesRegex(
                RuntimeError, r"bundleId bundle-1 has no seedId\."
            ):
                mod.resolve_team_id("token", "wf-1", "prod-1")

    def test_resolves_seed_id_from_included_bundle_ids(self) -> None:
        with patch.object(
            mod,
            "_asc_get",
            side_effect=[
                {
                    "data": {
                        "relationships": {
                            "product": {"data": {"id": "prod-1"}},
                        }
                    }
                },
                {
                    "data": {
                        "relationships": {
                            "bundleId": {"data": {"id": "bundle-1"}},
                        }
                    },
                    "included": [
                        {
                            "type": "bundleIds",
                            "id": "bundle-1",
                            "attributes": {"seedId": "TEAM123"},
                        }
                    ],
                },
            ],
        ):
            self.assertEqual(
                mod.resolve_team_id("token", "wf-1", "prod-1"), "TEAM123"
            )


if __name__ == "__main__":
    unittest.main()

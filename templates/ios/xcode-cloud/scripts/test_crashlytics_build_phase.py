import json
import unittest
from pathlib import Path


CRASHLYTICS_TEMPLATE = (
    Path(__file__).parents[2]
    / "xcode"
    / "crashlytics-upload.shellScript.pbxproj-line.txt"
)


def crashlytics_flutterfire_script() -> str:
    line = CRASHLYTICS_TEMPLATE.read_text(encoding="utf-8").strip()
    serialized = line.split("shellScript = ", 1)[1].strip()
    if serialized.endswith(";"):
        serialized = serialized[:-1].strip()
    return json.loads(serialized)


class CrashlyticsBuildPhaseTest(unittest.TestCase):
    def test_xcode_cloud_guard_precedes_optional_pub_cache_expansion(self):
        script = crashlytics_flutterfire_script()

        cloud_guard = script.index('if [ -n "${CI_XCODEBUILD_ACTION:-}" ]')
        pub_cache_expansion = script.index("${PUB_CACHE")

        self.assertLess(cloud_guard, pub_cache_expansion)


if __name__ == "__main__":
    unittest.main()

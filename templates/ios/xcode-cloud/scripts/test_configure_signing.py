import subprocess
import sys
import tempfile
import unittest
from pathlib import Path


SCRIPT = Path(__file__).parent.parent / "ci_pre_xcodebuild.sh.tpl"


def embedded_signing_script() -> str:
    contents = SCRIPT.read_text(encoding="utf-8")
    start_marker = "# BEGIN EMBEDDED SIGNING CONFIGURATION\n"
    end_marker = "# END EMBEDDED SIGNING CONFIGURATION"
    if start_marker not in contents or end_marker not in contents:
        raise AssertionError("pre-build script must embed its signing configuration")
    start = contents.index(start_marker) + len(start_marker)
    end = contents.index(end_marker, start)
    return contents[start:end]


class ConfigureSigningTest(unittest.TestCase):
    def test_removes_manual_profile_overrides_and_uses_cloud_team(self):
        project = """\
\t\t\t\tCODE_SIGN_STYLE = Manual;
\t\t\t\tDEVELOPMENT_TEAM = "";
\t\t\t\t"DEVELOPMENT_TEAM[sdk=iphoneos*]" = OLDTEAM123;
\t\t\t\tPROVISIONING_PROFILE_SPECIFIER = "";
\t\t\t\t"PROVISIONING_PROFILE_SPECIFIER[sdk=iphoneos*]" = "match AppStore com.example.app";
\t\t\t\t"CODE_SIGN_IDENTITY[sdk=iphoneos*]" = "iPhone Distribution";
"""
        with tempfile.TemporaryDirectory() as directory:
            project_path = Path(directory) / "project.pbxproj"
            project_path.write_text(project, encoding="utf-8")

            result = subprocess.run(
                [sys.executable, "-", str(project_path), "NEWTEAM123"],
                check=False,
                capture_output=True,
                text=True,
                input=embedded_signing_script(),
            )

            self.assertEqual(result.returncode, 0, result.stderr)
            updated = project_path.read_text(encoding="utf-8")
            self.assertIn("CODE_SIGN_STYLE = Automatic;", updated)
            self.assertIn("DEVELOPMENT_TEAM = NEWTEAM123;", updated)
            self.assertNotIn("Manual", updated)
            self.assertNotIn("PROVISIONING_PROFILE", updated)
            self.assertNotIn("CODE_SIGN_IDENTITY[sdk=iphoneos*]", updated)
            self.assertNotIn("OLDTEAM123", updated)

    def test_rejects_an_invalid_team_id_without_changing_project(self):
        project = "CODE_SIGN_STYLE = Manual;\n"
        with tempfile.TemporaryDirectory() as directory:
            project_path = Path(directory) / "project.pbxproj"
            project_path.write_text(project, encoding="utf-8")

            result = subprocess.run(
                [sys.executable, "-", str(project_path), "bad"],
                check=False,
                capture_output=True,
                text=True,
                input=embedded_signing_script(),
            )

            self.assertNotEqual(result.returncode, 0)
            self.assertIn("invalid Apple development team ID", result.stderr)
            self.assertEqual(project_path.read_text(encoding="utf-8"), project)

    def test_uses_project_signing_team_when_cloud_team_is_a_uuid(self):
        project = """\
\t\t\t\tCODE_SIGN_STYLE = Manual;
\t\t\t\tDEVELOPMENT_TEAM = "";
\t\t\t\t"DEVELOPMENT_TEAM[sdk=iphoneos*]" = R29V24CYVL;
\t\t\t\t"PROVISIONING_PROFILE_SPECIFIER[sdk=iphoneos*]" = "match AppStore com.example.app";
"""
        with tempfile.TemporaryDirectory() as directory:
            project_path = Path(directory) / "project.pbxproj"
            project_path.write_text(project, encoding="utf-8")

            result = subprocess.run(
                [
                    sys.executable,
                    "-",
                    str(project_path),
                    "247e3beb-7c0d-4efe-b397-6f3b76cbd982",
                ],
                check=False,
                capture_output=True,
                text=True,
                input=embedded_signing_script(),
            )

            self.assertEqual(result.returncode, 0, result.stderr)
            updated = project_path.read_text(encoding="utf-8")
            self.assertIn("DEVELOPMENT_TEAM = R29V24CYVL;", updated)
            self.assertNotIn("247e3beb", updated)


if __name__ == "__main__":
    unittest.main()

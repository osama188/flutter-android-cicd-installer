#!/bin/sh
set -euo pipefail

if [ -z "${CI_PRIMARY_REPOSITORY_PATH:-}" ]; then
  echo "CI_PRIMARY_REPOSITORY_PATH is not set."
  exit 1
fi

FLUTTER_HOME="${HOME}/flutter"
export PATH="${FLUTTER_HOME}/bin:${PATH}"

if ! command -v flutter >/dev/null 2>&1; then
  echo "flutter not found on PATH (expected ${FLUTTER_HOME}/bin). Ensure ci_post_clone.sh ran successfully."
  exit 1
fi

{{ENV_FAIL_FAST}}

cd "${CI_PRIMARY_REPOSITORY_PATH}"

resolve_release_tag() {
  candidate=""

  if [ -n "${CI_TAG:-}" ]; then
    candidate="${CI_TAG}"
  elif [ -n "${CI_GIT_REF:-}" ]; then
    case "${CI_GIT_REF}" in
      refs/tags/*) candidate="${CI_GIT_REF#refs/tags/}" ;;
      *) candidate="${CI_GIT_REF}" ;;
    esac
  else
    git fetch --tags --force --quiet origin 2>/dev/null || true
    candidate="$(git tag --points-at HEAD | grep -E '^ios-xc-(spm-)?v[0-9]+\.[0-9]+\.[0-9]+\+[0-9]+$' | head -n 1 || true)"
  fi

  if ! echo "${candidate}" | grep -qE '^ios-xc-(spm-)?v[0-9]+\.[0-9]+\.[0-9]+\+[0-9]+$'; then
    return 1
  fi

  echo "${candidate}"
}

TAG="$(resolve_release_tag || true)"
if [ -z "${TAG}" ]; then
  echo "Expected ios-xc-v<major>.<minor>.<patch>+<build> or ios-xc-spm-v<major>.<minor>.<patch>+<build> tag."
  echo "CI_TAG=${CI_TAG:-<unset>} CI_GIT_REF=${CI_GIT_REF:-<unset>}"
  case "${CI_GIT_REF:-}" in
    refs/heads/*)
      echo ""
      echo "This build was triggered by a branch push (${CI_GIT_REF#refs/heads/}), not a release tag."
      echo "In App Store Connect → Xcode Cloud → Workflow → Start Conditions:"
      echo "  - Enable Tag changes with prefix ios-xc-v (or ios-xc-spm-v for the SPM workflow)"
      echo "  - Disable Branch changes for release workflows"
      echo ""
      echo "Then release with:"
      echo "  git tag ios-xc-v1.1.4+36"
      echo "  git push origin ios-xc-v1.1.4+36"
      ;;
  esac
  git tag --points-at HEAD 2>/dev/null || true
  exit 1
fi

case "${TAG}" in
  ios-xc-spm-v*) TAG_BODY="${TAG#ios-xc-spm-v}" ;;
  ios-xc-v*)     TAG_BODY="${TAG#ios-xc-v}" ;;
  *) echo "Unexpected tag: ${TAG}"; exit 1 ;;
esac
VERSION_NAME="${TAG_BODY%%+*}"
BUILD_NUMBER="${TAG_BODY#*+}"

if ! echo "${TAG_BODY}" | grep -qE '^[0-9]+\.[0-9]+\.[0-9]+\+[0-9]+$'; then
  echo "Invalid tag format: ${TAG}"
  exit 1
fi

{{JQ_BLOCK}}

# Belt-and-suspenders: ci_post_clone should already enable SPM resolution.
defaults delete com.apple.dt.Xcode IDEPackageOnlyUseVersionsFromResolvedFile 2>/dev/null || true
defaults delete com.apple.dt.Xcode IDEDisableAutomaticPackageResolution 2>/dev/null || true

flutter build ios --config-only --release --no-codesign \
  --build-name="${VERSION_NAME}" \
  --build-number="${BUILD_NUMBER}"{{FLUTTER_DEFINE_FLAGS}}

{{ASSERT_DART_DEFINES}}

# GHA iOS uses Match (Manual signing in the Xcode project). Xcode Cloud uses
# Apple-managed automatic signing and cannot resolve match provisioning profiles.
echo "=== Configure automatic signing for Xcode Cloud ==="
PBXPROJ="ios/Runner.xcodeproj/project.pbxproj"
TEAM_ID="${CI_TEAM_ID:-}"
if [ -z "${TEAM_ID}" ]; then
  echo "CI_TEAM_ID is not set by Xcode Cloud."
  exit 1
fi
python3 - "${PBXPROJ}" "${TEAM_ID}" <<'PYTHON'
# BEGIN EMBEDDED SIGNING CONFIGURATION
import os
import re
import sys
from pathlib import Path

team_id_pattern = re.compile(r"^[A-Z0-9]{10}$")
profile_setting = re.compile(
    r'(?m)^[ \t]*"?PROVISIONING_PROFILE(?:_SPECIFIER)?(?:\[sdk=iphoneos\*\])?"?[ \t]*=.*;\r?\n?'
)
ios_identity_setting = re.compile(
    r'(?m)^[ \t]*"?CODE_SIGN_IDENTITY\[sdk=iphoneos\*\]"?'
    r'[ \t]*=.*;\r?\n?'
)
team_setting = re.compile(
    r'(?m)("?DEVELOPMENT_TEAM(?:\[sdk=iphoneos\*\])?"?[ \t]*=)[ \t]*[^;]*;'
)
signing_team_setting = re.compile(
    r'(?m)"?DEVELOPMENT_TEAM(?:\[sdk=iphoneos\*\])?"?'
    r'[ \t]*=[ \t]*"?([A-Z0-9]{10})"?;'
)

project_path = Path(sys.argv[1])
team_id = sys.argv[2]
original = project_path.read_text(encoding="utf-8")
if not team_id_pattern.fullmatch(team_id):
    project_team_ids = set(signing_team_setting.findall(original))
    if len(project_team_ids) != 1:
        print(
            f"error: invalid Apple development team ID: {team_id!r}; "
            "could not resolve one signing team from the Xcode project",
            file=sys.stderr,
        )
        raise SystemExit(1)
    team_id = project_team_ids.pop()
    print(f"Using Apple signing team from Xcode project: {team_id}")

updated = original.replace(
    "CODE_SIGN_STYLE = Manual;", "CODE_SIGN_STYLE = Automatic;"
)
updated = profile_setting.sub("", updated)
updated = ios_identity_setting.sub("", updated)
updated = team_setting.sub(rf"\1 {team_id};", updated)

if "CODE_SIGN_STYLE = Manual;" in updated:
    print("error: manual signing remains in the Xcode project", file=sys.stderr)
    raise SystemExit(1)
if "CODE_SIGN_STYLE = Automatic;" not in updated:
    print("error: no automatic signing setting found in the Xcode project", file=sys.stderr)
    raise SystemExit(1)
if "PROVISIONING_PROFILE" in updated:
    print("error: a provisioning profile override remains in the Xcode project", file=sys.stderr)
    raise SystemExit(1)

temporary_path = project_path.with_suffix(project_path.suffix + ".tmp")
temporary_path.write_text(updated, encoding="utf-8")
os.replace(temporary_path, project_path)
# END EMBEDDED SIGNING CONFIGURATION
PYTHON

echo "Signing settings after Xcode Cloud patch:"
grep -E 'CODE_SIGN_STYLE|DEVELOPMENT_TEAM|PROVISIONING_PROFILE|CODE_SIGN_IDENTITY' "${PBXPROJ}" || true

echo "Prepared iOS build ${VERSION_NAME} (${BUILD_NUMBER})"

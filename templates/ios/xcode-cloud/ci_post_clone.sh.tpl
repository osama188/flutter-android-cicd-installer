#!/bin/sh
set -euo pipefail

FLUTTER_VERSION="{{FLUTTER_VERSION}}"
FLUTTER_HOME="${HOME}/flutter"

if [ -z "${CI_PRIMARY_REPOSITORY_PATH:-}" ]; then
  echo "CI_PRIMARY_REPOSITORY_PATH is not set."
  exit 1
fi

if [ ! -d "${FLUTTER_HOME}/.git" ]; then
  # Clone the exact release tag in one step (shallow fetch + checkout by name fails).
  git clone https://github.com/flutter/flutter.git --depth 1 --branch "${FLUTTER_VERSION}" "${FLUTTER_HOME}"
else
  cd "${FLUTTER_HOME}"
  git fetch --depth 1 origin "refs/tags/${FLUTTER_VERSION}:refs/tags/${FLUTTER_VERSION}"
  git checkout "${FLUTTER_VERSION}"
fi

export PATH="${FLUTTER_HOME}/bin:${PATH}"

if ! flutter --version | grep -q "${FLUTTER_VERSION}"; then
  echo "Expected Flutter ${FLUTTER_VERSION} on PATH."
  flutter --version
  exit 1
fi

cd "${CI_PRIMARY_REPOSITORY_PATH}"

echo "=== Flutter config (SPM) ==="
flutter config --enable-swift-package-manager

# Xcode Cloud disables automatic SPM resolution by default. Flutter's first
# `build ios --config-only` adds plugin packages (e.g. firebase-ios-sdk) and
# needs xcodebuild to resolve them when Package.resolved is not in git yet.
echo "=== Xcode Cloud SPM package resolution ==="
defaults delete com.apple.dt.Xcode IDEPackageOnlyUseVersionsFromResolvedFile 2>/dev/null || true
defaults delete com.apple.dt.Xcode IDEDisableAutomaticPackageResolution 2>/dev/null || true

echo "=== Flutter precache (iOS) ==="
flutter precache --ios

echo "=== Flutter pub get ==="
flutter pub get

#!/usr/bin/env bash
# One-shot verification: platform bootstrap, static analysis, unit tests and
# a release APK build. Run from anywhere; exits non-zero on the first failure.
set -euo pipefail
cd "$(dirname "$0")/.."

step() { printf '\n\033[1m== %s ==\033[0m\n' "$*"; }

step "Toolchain"
flutter --version
dart --version

step "Dependencies"
flutter pub get

step "Platform folders (flutter create + patches)"
dart run tool/bootstrap.dart "$@"
flutter pub get

step "flutter analyze (must report: No issues found!)"
flutter analyze

step "Unit + widget tests"
flutter test

step "Release APK"
flutter build apk --release
ls -lh build/app/outputs/flutter-apk/app-release.apk

if [[ "$(uname)" == "Darwin" ]]; then
  step "iOS (no codesign)"
  flutter build ios --release --no-codesign
fi

step "All checks passed"

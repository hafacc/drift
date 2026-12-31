#!/bin/sh
# Check the generated project and the formatting. Xcode Cloud runs this after cloning, for
# every workflow; only `tests` checks anything, so that a release build can't fail here.
set -eu

workflow=$(printf '%s' "${CI_WORKFLOW:-}" | tr '[:upper:]' '[:lower:]')
if [ "$workflow" != tests ]; then
  echo "nothing to check in the workflow '${CI_WORKFLOW:-}'"
  exit 0
fi
# the machines that only run the already built tests don't have the source
if [ "${CI_XCODEBUILD_ACTION:-}" = test-without-building ]; then
  echo "nothing to check where the tests are already built"
  exit 0
fi

fail() {
  echo "error: $1" >&2
  exit 1
}

cd "$(dirname "$0")/.."
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT

# pinned: each xcodegen release writes the project a little differently, so an unpinned one
# fails the comparison below whenever Homebrew moves on
version=2.49.1
sha256=85a9fc411a8d0c1679093b9cd56f6cc4d6b360758eb8a0819cc730e10730f63b
curl -fsSL --retry 3 "https://github.com/yonaskolb/XcodeGen/releases/download/$version/xcodegen.zip" \
  -o "$scratch/xcodegen.zip" || fail "couldn't download xcodegen $version."
echo "$sha256  $scratch/xcodegen.zip" | shasum -a 256 -c - \
  || fail "the xcodegen $version download doesn't match its checksum."
unzip -q "$scratch/xcodegen.zip" -d "$scratch" || fail "couldn't unpack xcodegen $version."

# Xcode Cloud builds the committed project, so it must be what project.yml generates; it is
# generated in a copy, to leave the checkout as it was
cp -R . "$scratch/apple"
(cd "$scratch/apple" && "$scratch/xcodegen/bin/xcodegen" generate) \
  || fail "xcodegen couldn't generate the project from project.yml."
diff -ru Drift.xcodeproj "$scratch/apple/Drift.xcodeproj" \
  || fail "Drift.xcodeproj is out of date: run xcodegen generate in apple/ and commit it."

swift format lint --recursive --strict App AppCore Shared Widget WidgetCore iOSApp iOSWidget Tests \
  || fail "the formatting is off: see Linting in apple/README.md."
echo "the project and the formatting are fine"

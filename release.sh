#!/bin/bash
# Usage: change the number in VERSION, then run ./release.sh
# Builds the dmg, commits, tags, pushes and creates a GitHub release.
set -euo pipefail
cd "$(dirname "$0")"

fail() { echo "Error: $*" >&2; exit 1; }

VERSION="$(tr -d '[:space:]' < VERSION)"
[[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || fail "VERSION must look like 1.2.3, got '$VERSION'"
TAG="v$VERSION"

command -v gh >/dev/null || fail "GitHub CLI missing. Run: brew install gh"
gh auth status >/dev/null 2>&1 || fail "Not logged in. Run: gh auth login"
BRANCH="$(git symbolic-ref --short HEAD)" || fail "Check out a branch first"

git fetch --quiet --tags origin
if gh release view "$TAG" >/dev/null 2>&1; then
    fail "$TAG is already released. Change the VERSION file."
fi
# A tag without a release is fine only if a previous run stopped halfway on this same code.
if git rev-parse -q --verify "refs/tags/$TAG" >/dev/null; then
    [[ "$(git rev-parse "$TAG^{commit}")" == "$(git rev-parse HEAD)" && -z "$(git status --porcelain)" ]] \
        || fail "Tag $TAG already exists on other code. Change the VERSION file."
fi

# Build before committing, so a broken build never gets pushed.
./build.sh
DMG="Proofline-$VERSION.dmg"
cp Proofline.dmg "$DMG"

git add -A
git diff --cached --quiet || git commit -m "Release $TAG"
git rev-parse -q --verify "refs/tags/$TAG" >/dev/null || git tag -a "$TAG" -m "Proofline $VERSION"
git push --atomic origin "$BRANCH" "$TAG"

gh release create "$TAG" "$DMG" --verify-tag --title "Proofline $VERSION" --generate-notes
echo "Released $TAG"

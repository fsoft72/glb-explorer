#!/usr/bin/env bash
# Usage: scripts/release.sh <version>
# Bump config/version in project.godot, commit it, tag the commit as v<version>
# and push both (pushing the tag starts the release workflow).
set -euo pipefail

VERSION_FILE="project.godot"
SEMVER_RE='^[0-9]+\.[0-9]+\.[0-9]+$'

# Print usage and exit with an error.
_usage() {
	echo "Usage: $0 <version>   (e.g. $0 0.1.2)" >&2
	exit 1
}

[ $# -eq 1 ] || _usage
VERSION="$1"
[[ "$VERSION" =~ $SEMVER_RE ]] || { echo "Invalid version '$VERSION': expected X.Y.Z" >&2; exit 1; }

TAG="v$VERSION"
cd "$(dirname "$0")/.."

[ -z "$(git status --porcelain)" ] || { echo "Working tree is not clean: commit or stash first" >&2; exit 1; }
! git rev-parse -q --verify "refs/tags/$TAG" >/dev/null || { echo "Tag $TAG already exists" >&2; exit 1; }
grep -q '^config/version=' "$VERSION_FILE" || { echo "config/version not found in $VERSION_FILE" >&2; exit 1; }

sed -i "s|^config/version=.*|config/version=\"$VERSION\"|" "$VERSION_FILE"
printf '\n## Release %s\n- Version bumped to %s.\n' "$VERSION" "$VERSION" >> CHANGES.md
git add "$VERSION_FILE" CHANGES.md
git commit -q -m "Release $TAG"
git tag -a "$TAG" -m "Release $TAG"
echo "Created commit and tag $TAG"

git push
git push origin "$TAG"
echo "Pushed commit and tag $TAG"

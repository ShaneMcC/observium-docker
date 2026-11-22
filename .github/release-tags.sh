#!/bin/bash
# Works out the image tags for a release git tag and writes them as GitHub
# step outputs. Shared by release-on-tag.yml and check-base-image.yml so a
# base-image rebuild publishes exactly the same tag set as the original release
# (with a new dated tag).
#
#   .github/release-tags.sh v26.1-1-r1
#
# Outputs:
#   version=26.1-1-r1
#   observium=26.1-1
#   tags=26.1-1-r1 26.1-1 latest 26.1-1-r1-<YYYYMMDD>
#
# Fails if the tag isn't v<observium version>-r<n>, or if the Dockerfile at
# that tag doesn't build that Observium version.
set -euo pipefail

TAG="${1:?usage: $0 <git tag>}"
GITHUB_OUTPUT="${GITHUB_OUTPUT:-/dev/stdout}"

if ! [[ "${TAG}" =~ ^v([0-9]+(\.[0-9]+)+(-[0-9]+)?)-r[0-9]+$ ]]; then
	echo "::error::${TAG} is not a release tag (expected v<observium version>-r<n>, e.g. v26.1-1-r1)"
	exit 1
fi

VERSION="${TAG#v}"
OBSERVIUM="${BASH_REMATCH[1]}"

DOCKERFILE_VERSION="$(git show "${TAG}:Dockerfile" | sed -n 's/^ARG OBSERVIUM_VERSION=//p')"
if [ "${DOCKERFILE_VERSION}" != "v${OBSERVIUM}" ]; then
	echo "::error::${TAG} says Observium v${OBSERVIUM} but its Dockerfile has OBSERVIUM_VERSION=${DOCKERFILE_VERSION}"
	exit 1
fi

DATE="$(date -u +%Y%m%d)"

{
	echo "version=${VERSION}"
	echo "observium=${OBSERVIUM}"
	echo "tags=${VERSION} ${OBSERVIUM} latest ${VERSION}-${DATE}"
} >> "${GITHUB_OUTPUT}"

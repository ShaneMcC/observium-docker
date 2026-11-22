#!/bin/bash
# Checks DanielleHuisman/observium-community-edition for a newer release than
# the Dockerfile's OBSERVIUM_VERSION and, if there is one, updates the
# Dockerfile in place. Needs `gh` (GH_TOKEN) and jq.
#
# Outputs (GITHUB_OUTPUT): changes_detected, current, latest
set -euo pipefail

UPSTREAM="DanielleHuisman/observium-community-edition"

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" &> /dev/null && pwd)"
DOCKERFILE="${SCRIPT_DIR}/../Dockerfile"
GITHUB_OUTPUT="${GITHUB_OUTPUT:-/dev/stdout}"
GITHUB_STEP_SUMMARY="${GITHUB_STEP_SUMMARY:-/dev/null}"

CURRENT="$(sed -n 's/^ARG OBSERVIUM_VERSION=//p' "${DOCKERFILE}")"
LATEST="$(gh api "repos/${UPSTREAM}/releases/latest" --jq .tag_name)"

if [ -z "${CURRENT}" ] || [ -z "${LATEST}" ]; then
	echo "Unable to determine versions (current='${CURRENT}', latest='${LATEST}')"
	exit 1
fi

echo "current=${CURRENT}" >> "${GITHUB_OUTPUT}"
echo "latest=${LATEST}" >> "${GITHUB_OUTPUT}"

# Only move forwards (sort -V orders v26.1 < v26.1-1 < v26.2).
NEWEST="$(printf '%s\n' "${CURRENT}" "${LATEST}" | sort -V | tail -n1)"
if [ "${LATEST}" = "${CURRENT}" ] || [ "${NEWEST}" != "${LATEST}" ]; then
	echo "Observium \`${CURRENT}\` is up to date (upstream latest: \`${LATEST}\`)" | tee -a "${GITHUB_STEP_SUMMARY}"
	echo "changes_detected=false" >> "${GITHUB_OUTPUT}"
	exit 0
fi

sed -i "s/^ARG OBSERVIUM_VERSION=.*/ARG OBSERVIUM_VERSION=${LATEST}/" "${DOCKERFILE}"
git --no-pager diff -- "${DOCKERFILE}"

echo "Observium \`${CURRENT}\` => \`${LATEST}\`" | tee -a "${GITHUB_STEP_SUMMARY}"
echo "changes_detected=true" >> "${GITHUB_OUTPUT}"

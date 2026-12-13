#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."

MODE="${1:---build}"
case "${MODE}" in
--build | --version) ;;
*)
    echo "usage: $0 [--build|--version]" >&2
    exit 2
    ;;
esac

BASE_TAG=$(awk '$1=="FROM" && $NF=="os" {print $2}' Containerfile | head -1 || true)
MARKER=$(git -c safe.directory='*' log -1 --format=%H -G'FROM .* AS os' -- Containerfile || true)

if [[ -z "${BASE_TAG}" || -z "${MARKER}" ]]; then
    echo "error: no 'FROM ... AS os' line in git history - commit the Containerfile" >&2
    exit 1
fi

BUILD=$(git -c safe.directory='*' rev-list --count "${MARKER}..HEAD")

if [[ "${MODE}" == --version ]]; then
    echo "${BASE_TAG##*:}.${BUILD}"
else
    echo "${BUILD}"
fi

#!/bin/bash
set -euo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=/dev/null
. "${here}/../rubicon.env"

printf 'ghcr.io/%s/%s:%s\n' "${REPO_ORGANIZATION,,}" "${IMAGE_NAME}" "${DEFAULT_TAG}"

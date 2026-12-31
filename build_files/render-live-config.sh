#!/bin/bash
set -eou pipefail

. /ctx/rubicon.env
PAYLOAD_IMAGE=$(/ctx/build_files/payload-image.sh)

: "${NAME:?}" "${ID:?}" "${LIVE_LABEL:?}" "${DISTRO_LOGO:?}"
INSTALLER_NAME=${INSTALLER_NAME:-Install ${NAME}}

render() {
    local file=$1
    sed \
        -e "s|\${NAME}|${NAME}|g" \
        -e "s|\${ID}|${ID}|g" \
        -e "s|\${URL}|${URL}|g" \
        -e "s|\${IMAGE_DESC}|${IMAGE_DESC}|g" \
        -e "s|\${PAYLOAD_IMAGE}|${PAYLOAD_IMAGE}|g" \
        -e "s|\${LIVE_LABEL}|${LIVE_LABEL}|g" \
        -e "s|\${DISTRO_LOGO}|${DISTRO_LOGO}|g" \
        -e "s|\${INSTALLER_NAME}|${INSTALLER_NAME}|g" \
        -e "s|\${REPO_ORGANIZATION}|${REPO_ORGANIZATION}|g" \
        "$file" >"${file}.rendered"
    chmod --reference="$file" "${file}.rendered"
    mv "${file}.rendered" "$file"
}

for f in \
    /etc/bootc-installer/branding.json \
    /etc/bootc-installer/recipe.json \
    /etc/bootc-installer/images.json \
    /etc/bootc-installer/media-input.json \
    /usr/lib/image-builder/bootc/iso.yaml \
    /usr/lib/systemd/system/rubicon-live-setup.service \
    /usr/share/applications/org.tunaos.InstallerCosmic.desktop \
    ; do
    [[ -f "$f" ]] && render "$f"
done

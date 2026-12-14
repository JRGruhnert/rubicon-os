#!/bin/bash
set -eou pipefail

. /ctx/rubicon.env
PAYLOAD_IMAGE=$(/ctx/payload-image.sh)

: "${NAME:?}" "${ID:?}" "${LIVE_LABEL:?}" "${DISTRO_LOGO:?}"
INSTALLER_NAME=${INSTALLER_NAME:-Install ${NAME}}
INSTALLER_SUMMARY=${INSTALLER_SUMMARY:-Install ${NAME} to disk}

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
        -e "s|\${INSTALLER_APP}|${INSTALLER_APP}|g" \
        -e "s|\${INSTALLER_NAME}|${INSTALLER_NAME}|g" \
        -e "s|\${INSTALLER_SUMMARY}|${INSTALLER_SUMMARY}|g" \
        "$file" >"${file}.rendered"
    mv "${file}.rendered" "$file"
}

for f in \
    /etc/bootc-installer/branding.json \
    /etc/bootc-installer/recipe.json \
    /etc/bootc-installer/images.json \
    /etc/xdg/autostart/bootc-installer.desktop \
    /usr/lib/image-builder/bootc/iso.yaml \
    /usr/lib/systemd/system/rubicon-live-setup.service \
    /usr/libexec/rubicon/live-installer \
    "/usr/share/applications/${INSTALLER_APP}.desktop" \
    /usr/share/polkit-1/actions/org.bootcinstaller.Installer.policy; do
    [[ -f "$f" ]] && render "$f"
done

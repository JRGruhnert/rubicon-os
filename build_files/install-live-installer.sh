#!/bin/bash
set -euxo pipefail

if [[ -z "${DBUS_SESSION_BUS_ADDRESS:-}" && -z "${RUBICON_FLATPAK_BUS:-}" ]]; then
    command -v dbus-run-session >/dev/null || {
        echo "error: dbus-run-session is missing; the installer Flatpak needs a session bus" >&2
        exit 1
    }
    # /tmp is a tmpfs in the Containerfile RUN, so the bus and dconf state
    # vanish with the build layer instead of being baked into the image.
    work=/tmp/rubicon-flatpak
    install -d -m 0700 "${work}/home" "${work}/run"
    export HOME="${work}/home" XDG_RUNTIME_DIR="${work}/run" RUBICON_FLATPAK_BUS=1
    exec dbus-run-session -- "$0" "$@"
fi

. /ctx/rubicon.env

flatpak remote-add --system --if-not-exists flathub https://flathub.org/repo/flathub.flatpakrepo
flatpak remote-add --system --if-not-exists "${INSTALLER_FLATPAK_REMOTE}" "${INSTALLER_REMOTE}"

flatpak install --system --noninteractive -y flathub "${INSTALLER_RUNTIME}" </dev/null
flatpak install --system --noninteractive -y "${INSTALLER_FLATPAK_REMOTE}" "${INSTALLER_APP}" </dev/null

install -d -m 0755 /var/fisherman-tmp

# Rebrand the frontend.
app=$(readlink -f /var/lib/flatpak/app/"${INSTALLER_APP}"/*/*/active)
export_dir=/var/tmp/rubicon-installer
branch=$(basename "$(dirname "$(dirname "${app}")")")
arch=$(basename "$(dirname "$(dirname "$(dirname "${app}")")")")

install -d "${export_dir}/build/files" "${export_dir}/build/export"
cp -a "${app}/files/." "${export_dir}/build/files/"
cp -a "${app}/export/." "${export_dir}/build/export/"
cp -a "${app}/metadata" "${export_dir}/build/metadata"

sed -i "s|^name=.*|name=${INSTALLER_NAME}|" "${export_dir}/build/metadata"
for metainfo in "${export_dir}"/build/export/share/metainfo/*.xml; do
    [[ -f "${metainfo}" ]] || continue
    sed -i \
        -e "s|<name>[^<]*</name>|<name>${INSTALLER_NAME}</name>|" \
        -e "s|<summary>[^<]*</summary>|<summary>${INSTALLER_SUMMARY}</summary>|" \
        "${metainfo}"
done

flatpak build-export --arch="${arch}" --disable-fsync "${export_dir}/repo" "${export_dir}/build" "${branch}"
flatpak build-update-repo "${export_dir}/repo"

flatpak uninstall --system --noninteractive -y "${INSTALLER_APP}"
flatpak install --system --noninteractive -y --no-gpg-verify "${export_dir}/repo" "${INSTALLER_APP}" </dev/null
rm -rf "${export_dir}"

# The window list and the app grid resolve icons by app id, so the logo is installed
# under that name too - the re-export still carries TunaOS' icon files.
for apps in /usr/share/icons/hicolor/*/apps; do
    [[ -f "${apps}/rubicon-logo.png" ]] && cp -f "${apps}/rubicon-logo.png" "${apps}/${INSTALLER_APP}.png"
done

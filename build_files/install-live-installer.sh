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

flatpak remote-add --system --if-not-exists flathub https://flathub.org/repo/flathub.flatpakrepo
flatpak remote-add --system --if-not-exists tunaos "${INSTALLER_REMOTE}"

flatpak install --system --noninteractive -y flathub "${INSTALLER_RUNTIME}" </dev/null
flatpak install --system --noninteractive -y tunaos "${INSTALLER_APP}" </dev/null

# The Flatpak frontend stages its bundled /app/bin/fisherman into the
# host-visible app cache and runs it through flatpak-spawn, so it needs no
# host-wide symlink. It does need its OCI scratch directory.
install -d -m 0755 /var/fisherman-tmp

flatpak uninstall --system --noninteractive -y --unused </dev/null

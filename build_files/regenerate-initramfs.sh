#!/bin/bash
set -euo pipefail

kver="${1:-$(rpm -q --queryformat='%{VERSION}-%{RELEASE}.%{ARCH}' kernel-core)}"
image="/usr/lib/modules/${kver}/initramfs.img"

root_target=
restore_root() {
    if [[ -n "${root_target}" ]]; then
        rm -rf /root
        ln -s "${root_target}" /root
    fi
}
trap restore_root EXIT

if [[ -L /root ]]; then
    root_target=$(readlink /root)
    rm -f /root
    mkdir -m 0700 /root
fi

DRACUT_NO_XATTR=1 dracut -vf --reproducible -f "${image}" "${kver}"
chmod 0600 "${image}"

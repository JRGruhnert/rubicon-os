#!/bin/bash

set -ouex pipefail

# live-only content: installer config, live-session units, ISO contract files
cp -avf "/ctx/live_files"/. /

# brand
/ctx/build_files/render-live-config.sh

dnf5 install -y dracut-live dracut-network \
    squashfs-tools xorriso isomd5sum \
    grub2-common grub2-tools grub2-efi-x64-cdboot grub2-pc-modules

mkdir -p /boot/efi && cp -ra /usr/lib/efi/*/*/EFI /boot/efi

systemctl enable rubicon-live-setup.service

rm -rf /run/dnf

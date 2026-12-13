#!/bin/bash

set -ouex pipefail

cp -avf "/ctx/system_files"/. /

dnf5 install -y tmux fastfetch toolbox chezmoi zoxide zsh

systemctl enable podman.socket
systemctl enable flatpak-preinstall.service
systemctl enable linger-users.service

rm -rf /run/dnf

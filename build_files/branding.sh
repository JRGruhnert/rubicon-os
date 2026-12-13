#!/usr/bin/env bash
set -ouex pipefail

. /ctx/rubicon.env

eval "$(grep -E '^VERSION_ID=' /usr/lib/os-release)"

if [[ -z "${RUBICON_BUILD:-}" ]]; then
    echo "error: RUBICON_BUILD missing - build via 'just build' / 'just build-live'" >&2
    exit 1
fi
VERSION="${VERSION_ID}.${RUBICON_BUILD}"

OS=/usr/lib/os-release
sed -i \
    -e "s|^NAME=.*|NAME=\"${NAME}\"|" \
    -e "s|^VERSION=.*|VERSION=\"${VERSION}\"|" \
    -e "s|^PRETTY_NAME=.*|PRETTY_NAME=\"${NAME} ${VERSION}\"|" \
    -e "s|^ID=.*|ID=${ID}\nID_LIKE=\"fedora\"|" \
    -e "s|^VARIANT=.*|VARIANT=\"${VARIANT}\"|" \
    -e "s|^VARIANT_ID=.*|VARIANT_ID=${ID}|" \
    -e "s|^LOGO=.*|LOGO=${ID}-logo|" \
    -e "s|^DEFAULT_HOSTNAME=.*|DEFAULT_HOSTNAME=${ID}|" \
    -e "s|^HOME_URL=.*|HOME_URL=\"${URL}\"|" \
    -e "s|^DOCUMENTATION_URL=.*|DOCUMENTATION_URL=\"${URL}\"|" \
    -e "s|^SUPPORT_URL=.*|SUPPORT_URL=\"${URL}/issues\"|" \
    -e "s|^BUG_REPORT_URL=.*|BUG_REPORT_URL=\"${URL}/issues\"|" \
    -e "s|^CPE_NAME=.*|CPE_NAME=\"cpe:/o:${ID}:${ID}:${VERSION_ID}\"|" \
    "$OS"

grep -q '^VARIANT=' "$OS" || echo "VARIANT=\"${VARIANT}\"" >>"$OS"
grep -q '^VARIANT_ID=' "$OS" || echo "VARIANT_ID=${ID}" >>"$OS"
grep -q '^LOGO=' "$OS" || echo "LOGO=${ID}-logo" >>"$OS"
printf 'IMAGE_ID="%s"\nIMAGE_VERSION="%s"\n' "$ID" "$VERSION" >>"$OS"

sed -i "s|^Fedora release.*|${NAME} release ${VERSION}|" /usr/lib/fedora-release

WM=/usr/share/rubicon/branding/watermark.png
if [ -s "$WM" ]; then
    install -Dm644 "$WM" /usr/share/plymouth/themes/spinner/watermark.png
    printf '[Daemon]\nTheme=spinner\n' >/etc/plymouth/plymouthd.conf
    kver=$(rpm -q --queryformat='%{VERSION}-%{RELEASE}.%{ARCH}' kernel-core)
    DRACUT_NO_XATTR=1 dracut -vf --reproducible \
        -f "/usr/lib/modules/${kver}/initramfs.img" "${kver}"
    chmod 0600 "/usr/lib/modules/${kver}/initramfs.img"
fi

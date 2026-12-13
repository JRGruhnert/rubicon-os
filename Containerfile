### STAGE 1
# Allow build scripts to be referenced without being copied into the final image
FROM scratch AS ctx
COPY build_files /
COPY rubicon.env /rubicon.env
COPY system_files /system_files
COPY live_files /live_files

### STAGE 2
# Renders prebuild assets into /out; build tools stay in this stage
FROM quay.io/fedora/fedora:45 AS prebuild

RUN --mount=type=cache,dst=/var/cache \
    dnf5 install -y ImageMagick librsvg2 python3-pillow dejavu-sans-fonts fontconfig
RUN --mount=type=bind,from=ctx,source=/,target=/ctx \
    OUT=/out bash /ctx/prebuild/generate.sh

### STAGE 3
# Rust toolchain, shared by the two binary stages below
FROM quay.io/fedora/fedora:45 AS rust-toolchain
RUN --mount=type=cache,dst=/var/cache \
    dnf5 install -y cargo rust gcc gcc-c++ pkg-config cmake clang \
        wayland-devel libxkbcommon-devel mesa-libEGL-devel mesa-libGL-devel \
        vulkan-loader-devel fontconfig-devel freetype-devel expat-devel \
        libX11-devel libXcursor-devel libXrandr-devel libXi-devel libinput-devel \
        openssl-devel dbus-devel systemd-devel

# Each binary stage builds its crate twice: once with only the manifests and a stub main,
# which lands the dependency tree in its own layer, and once with the real source, so a
# code change recompiles the crate alone.

### STAGE 4
FROM rust-toolchain AS applet
COPY rubicon-applet/Cargo.toml rubicon-applet/Cargo.lock /src/
RUN --mount=type=cache,dst=/cargo-home,id=rust-cargo \
    --mount=type=cache,dst=/src/target,id=applet-target \
    mkdir -p /src/src && echo 'fn main() {}' > /src/src/main.rs \
 && CARGO_HOME=/cargo-home cargo build --release --manifest-path /src/Cargo.toml
COPY rubicon-applet /src
RUN --mount=type=cache,dst=/cargo-home,id=rust-cargo \
    --mount=type=cache,dst=/src/target,id=applet-target \
    CARGO_HOME=/cargo-home cargo build --release --manifest-path /src/Cargo.toml \
 && install -Dm755 /src/target/release/rubicon-applet /out/rubicon-applet

### STAGE 5
FROM rust-toolchain AS cli
COPY rubicon-cli/Cargo.toml rubicon-cli/Cargo.lock /src/
RUN --mount=type=cache,dst=/cargo-home,id=rust-cargo \
    --mount=type=cache,dst=/src/target,id=cli-target \
    mkdir -p /src/src && echo 'fn main() {}' > /src/src/main.rs \
 && CARGO_HOME=/cargo-home cargo build --release --manifest-path /src/Cargo.toml
COPY rubicon-cli /src
RUN --mount=type=cache,dst=/cargo-home,id=rust-cargo \
    --mount=type=cache,dst=/src/target,id=cli-target \
    CARGO_HOME=/cargo-home cargo build --release --manifest-path /src/Cargo.toml \
 && install -Dm755 /src/target/release/rubicon /out/rubicon \
 && /out/rubicon completions bash > /out/rubicon.bash \
 && /out/rubicon completions zsh > /out/_rubicon \
 && /out/rubicon man > /out/rubicon.1

### STAGE 6
FROM quay.io/fedora-ostree-desktops/cosmic-atomic:45 AS os

# IMMUTABLE /opt
RUN rm /opt && mkdir /opt

# MODIFICATIONS
RUN --mount=type=bind,from=ctx,source=/,target=/ctx \
    --mount=type=cache,dst=/var/cache \
    --mount=type=cache,dst=/var/log \
    --mount=type=tmpfs,dst=/tmp \
    /ctx/build.sh

# BRANDING
COPY --from=prebuild /out/ /
# Build number stamped by `just build`: commits since the Fedora base last changed.
ARG RUBICON_BUILD=
RUN --mount=type=bind,from=ctx,source=/,target=/ctx \
    --mount=type=tmpfs,dst=/tmp \
    --mount=type=tmpfs,dst=/var/tmp \
    bash /ctx/branding.sh

# APPLET + CLI
COPY --from=applet /out/rubicon-applet /usr/bin/rubicon-applet
COPY --from=cli /out/rubicon /usr/bin/rubicon
COPY --from=cli /out/rubicon.bash /usr/share/bash-completion/completions/rubicon
COPY --from=cli /out/_rubicon /usr/share/zsh/site-functions/_rubicon
COPY --from=cli /out/rubicon.1 /usr/share/man/man1/rubicon.1
COPY --chmod=0644 rubicon-applet/resources/io.github.jrgruhnert.RubiconApplet.desktop /usr/share/applications/

# LINTING (Verification)
RUN bootc container lint

### STAGE 7
FROM os AS live

ARG INSTALLER_REMOTE=oci+https://raw.githubusercontent.com/tuna-os/docs/main/static/flatpak
ARG INSTALLER_APP=org.tunaos.InstallerCosmic
ARG INSTALLER_RUNTIME=org.freedesktop.Platform//25.08

# live boot + installer toolchain
RUN --mount=type=bind,from=ctx,source=/,target=/ctx \
    --mount=type=cache,dst=/var/cache \
    --mount=type=cache,dst=/var/log \
    --mount=type=tmpfs,dst=/tmp \
    /ctx/build-live.sh

# The COSMIC frontend
RUN flatpak remote-add --system --if-not-exists flathub https://flathub.org/repo/flathub.flatpakrepo \
 && flatpak remote-add --system --if-not-exists tunaos "${INSTALLER_REMOTE}" \
 && flatpak install --system --noninteractive -y flathub "${INSTALLER_RUNTIME}" \
 && flatpak install --system --noninteractive -y tunaos "${INSTALLER_APP}" \
 && ln -sf "$(find /var/lib/flatpak/app/${INSTALLER_APP} -name fisherman -type f | head -1)" \
      /usr/local/bin/fisherman \
 && install -d -m 0755 /var/fisherman-tmp \
 && flatpak uninstall --system --noninteractive -y --unused

# the live initramfs must carry dmsquash-live, which only this stage installs
RUN kver=$(rpm -q --queryformat='%{VERSION}-%{RELEASE}.%{ARCH}' kernel-core) \
 && DRACUT_NO_XATTR=1 dracut -vf --reproducible \
      -f "/usr/lib/modules/${kver}/initramfs.img" "${kver}" \
 && chmod 0600 "/usr/lib/modules/${kver}/initramfs.img"

RUN bootc container lint

set dotenv-filename := "rubicon.env"
set dotenv-load

export image_name := env_var("IMAGE_NAME")
export live_image_name := env_var("IMAGE_NAME") + "-live"
export repo_organization := env_var("REPO_ORGANIZATION")
export image_desc := env_var("IMAGE_DESC")
export default_tag := env_var("DEFAULT_TAG")

[private]
default:
    @just --list

# Check Just Syntax
[group('Just')]
check:
    just --unstable --fmt --check -f Justfile

# Fix Just Syntax
[group('Just')]
fix:
    just --unstable --fmt -f Justfile

# Clean Repo
[group('Utility')]
clean:
    #!/usr/bin/env bash
    set -eoux pipefail
    rm -rf output/

# Build the image using the specified parameters
build $target_image=image_name $tag=default_tag:
    #!/usr/bin/env bash

    set -euox pipefail

    BUILD_ARGS=()
    LABELS=()
    RUBICON_VERSION=$(./build_files/rubicon-version.sh --version)
    BUILD_ARGS+=("--build-arg" "RUBICON_BUILD=${RUBICON_VERSION##*.}")

    if [[ -z "$(git -c safe.directory='*' status -s)" ]]; then
        GIT_SHA=$(git -c safe.directory='*' rev-parse --short HEAD)
        LABELS+=("--label" "org.opencontainers.image.documentation=https://raw.githubusercontent.com/{{ repo_organization }}/{{ image_name }}/${GIT_SHA}/README.md")
        LABELS+=("--label" "org.opencontainers.image.source=https://github.com/{{ repo_organization }}/{{ image_name }}/blob/${GIT_SHA}/Containerfile")
        LABELS+=("--label" "org.opencontainers.image.url=https://github.com/{{ repo_organization }}/{{ image_name }}/tree/${GIT_SHA}")
        LABELS+=("--label" "org.opencontainers.image.version=${RUBICON_VERSION}")
    fi

    LABELS+=("--label" "org.opencontainers.image.created=$(date -u +%Y\-%m\-%d\T%H\:%M\:%S\Z)")
    LABELS+=("--label" "org.opencontainers.image.description={{ image_desc }}")
    LABELS+=("--label" "org.opencontainers.image.title={{ image_name }}")
    LABELS+=("--label" "org.opencontainers.image.vendor={{ repo_organization }}")

    # This actually builds the payload image (the OS that gets installed)
    PODMAN_BUILD_ARGS=("${BUILD_ARGS[@]}" "${LABELS[@]}" --pull="${PODMAN_PULL:-missing}" --target os --tag "${target_image}:${tag}" --file Containerfile)

    # Optional resource caps so a long build does not eat the whole machine:
    #   PODMAN_CPUSET=0-3      pin the build to 4 threads, leaving 4 for the desktop
    #   PODMAN_CPU_QUOTA=400000  cap at 4 CPUs worth of time (100000 us = 1 CPU)
    LIMITS=()
    [[ -n "${PODMAN_CPUSET:-}" ]] && LIMITS+=(--cpuset-cpus "${PODMAN_CPUSET}")
    [[ -n "${PODMAN_CPU_QUOTA:-}" ]] && LIMITS+=(--cpu-quota "${PODMAN_CPU_QUOTA}")

    sudo podman build "${LIMITS[@]}" "${PODMAN_BUILD_ARGS[@]}" .

# Build the live/installer image (payload + live boot + installer Flatpak)
[group('Build container image')]
build-live $target_image=("localhost/" + live_image_name) $tag=default_tag:
    #!/usr/bin/env bash
    set -euox pipefail

    LIMITS=()
    [[ -n "${PODMAN_CPUSET:-}" ]] && LIMITS+=(--cpuset-cpus "${PODMAN_CPUSET}")
    [[ -n "${PODMAN_CPU_QUOTA:-}" ]] && LIMITS+=(--cpu-quota "${PODMAN_CPU_QUOTA}")

    RUBICON_BUILD=$(./build_files/rubicon-version.sh --build)

    sudo podman build "${LIMITS[@]}" --pull="${PODMAN_PULL:-missing}" --target live \
        --build-arg "RUBICON_BUILD=${RUBICON_BUILD}" \
        --tag "${target_image}:${tag}" --file Containerfile .

# Split the image for smaller updates (rpm-ostree chunking)
ostree-rechunk $target_image=image_name $tag=default_tag:
    #!/usr/bin/env bash

    set -xeuo pipefail

    # Use the already-built local image to avoid pulling from a remote registry
    RPM_OSTREE_CHUNKER_IMAGE="localhost/${target_image}:${tag}"

    GRAPHROOT="$(sudo podman info --format '{{ '{{.Store.GraphRoot}}' }}')"

    sudo podman run --rm --pull=never --privileged \
      --mount=type=image,src="${target_image}:${tag}",target=/rpm-ostree \
      --mount=type=bind,src=${GRAPHROOT},target=/run/host-container-storage,rw \
      --mount=type=tmpfs,target=/run/rpm-ostree-storage \
      --entrypoint /usr/bin/rpm-ostree \
      "${RPM_OSTREE_CHUNKER_IMAGE}" \
      compose build-chunked-oci \
      --max-layers 127 \
      --format-version=2 \
      --bootc \
      --rootfs /rpm-ostree \
      --output "containers-storage:[overlay@/run/host-container-storage+/run/rpm-ostree-storage]localhost/${target_image}:${tag}"

# Generate Default Tag
[group('Utility')]
generate-default-tag $tag=default_tag:
    #!/usr/bin/env bash
    set -eoux pipefail

    echo "${tag}"

# Generate Tags
[group('Utility')]
generate-build-tags $target_image=image_name $tag=default_tag:
    #!/usr/bin/env bash
    set -eoux pipefail

    DATE=$(date +%Y%m%d)
    BUILD_TAGS=()
    if [[ -z "$(git -c safe.directory='*' status -s)" ]]; then
        GIT_SHA=$(git -c safe.directory='*' rev-parse --short HEAD)
        BUILD_TAGS+=("${tag}-${GIT_SHA}")
        BUILD_TAGS+=("${tag}-${DATE}-${GIT_SHA}")
        BUILD_TAGS+=("${DATE}-${GIT_SHA}")
    fi

    BUILD_TAGS+=("${DATE}")
    BUILD_TAGS+=("${tag}")
    BUILD_TAGS+=("${tag}-${DATE}")

    echo "${BUILD_TAGS[@]}"

# Tag Images
[group('Utility')]
tag-images $target_image=image_name $tag=default_tag tags="":
    #!/usr/bin/env bash
    set -eoux pipefail

    # Get Image, and untag
    IMAGE=$(sudo podman inspect ${target_image}:${tag} | jq -r .[].Id)
    sudo podman untag ${IMAGE}

    # Tag Image
    for tag in {{ tags }}; do
        sudo podman tag $IMAGE "${target_image}:${tag}"
    done

    # Show Images
    sudo podman images

# Image Name
[group('Utility')]
[private]
image_name $target_image=image_name:
    #!/usr/bin/env bash
    set -eoux pipefail

    echo "${image_name}"

# Build the COSMIC panel applet (release)
[group('Applet')]
applet:
    #!/usr/bin/env bash
    set -eoux pipefail
    cargo build --release --manifest-path rubicon-applet/Cargo.toml

# Build the rubicon CLI (release)
[group('CLI')]
cli:
    #!/usr/bin/env bash
    set -eoux pipefail

    cargo build --release --manifest-path rubicon-cli/Cargo.toml

# Build the generic-iso with osbuild image-builder
_build-iso $target_image $live_image $tag:
    #!/usr/bin/env bash
    set -eoux pipefail

    # both images live in rootful storage already; image-builder reads it directly
    for image in "${live_image}:${tag}" "${target_image}:${tag}"; do
        if ! sudo podman image exists "${image}"; then
            echo "missing ${image} - build it first: just build && just build-live" >&2
            exit 1
        fi
    done

    sudo image-builder build \
        --bootc-ref "${live_image}:${tag}" \
        --bootc-installer-payload-ref "${target_image}:${tag}" \
        --output-dir output \
        generic-iso

    # image-builder writes as root; qemus/qemu opens hybrid ISOs read-write, so hand output back
    sudo chown -R "${SUDO_UID:-$(id -u)}:${SUDO_GID:-$(id -g)}" output

# Build the live installer ISO
[group('Build live ISO')]
build-iso $target_image=("localhost/" + image_name) $live_image=("localhost/" + live_image_name) $tag=default_tag: && (_build-iso target_image live_image tag)

# Rebuild both images, then the ISO (one sudo prompt)
[group('Build live ISO')]
rebuild-iso $target_image=("localhost/" + image_name) $live_image=("localhost/" + live_image_name) $tag=default_tag:
    #!/usr/bin/env bash
    set -eoux pipefail

    # A build outlives sudo's default five-minute timestamp, which is why a chain of
    # recipes used to ask again for every step. Ask once, then keep it warm.
    sudo -v
    # set +x keeps the keepalive out of the build log
    ( set +x; while sudo -n true 2>/dev/null; do sleep 60; done ) &
    keepalive=$!
    trap 'kill "${keepalive}" 2>/dev/null || true' EXIT

    just build "${target_image}" "${tag}"
    just build-live "${live_image}" "${tag}"
    just _build-iso "${target_image}" "${live_image}" "${tag}"

# Boot the newest ISO in a VM (qemux/qemu); console at http://localhost:8006
[group('Run virtual machine')]
run-vm-iso $target_image=("localhost/" + image_name) $live_image=("localhost/" + live_image_name) $tag=default_tag:
    #!/usr/bin/env bash
    set -eoux pipefail

    # image-builder names artifacts bootc-<id>-<version>-<type>-<arch>.<ext>
    image_file=$(ls -t output/*.iso 2>/dev/null | head -1 || true)

    if [[ -z "${image_file}" ]]; then
        just build-iso "${target_image}" "${live_image}" "${tag}"
        image_file=$(ls -t output/*.iso 2>/dev/null | head -1 || true)
    fi

    port=8006
    while grep -q :${port} <<< $(ss -tunalp); do
        port=$(( port + 1 ))
    done
    echo "Using Port: ${port}"
    echo "Connect to http://localhost:${port}"

    (sleep 30 && xdg-open http://localhost:"${port}") &

    podman run --rm --privileged --pull=newer \
        --publish "127.0.0.1:${port}:8006" \
        --env "CPU_CORES=4" \
        --env "RAM_SIZE=8G" \
        --env "DISK_SIZE=64G" \
        --env "TPM=Y" \
        --env "GPU=Y" \
        --device=/dev/kvm \
        --volume "${PWD}/${image_file}:/boot.iso" \
        docker.io/qemux/qemu

# Generate the cosign key pair CI signs with (writes cosign.key + cosign.pub)
[group('Signing')]
cosign-key:
    #!/usr/bin/env bash
    set -euo pipefail

    # keep in sync with cosign-release in .github/workflows/build.yml
    COSIGN_VERSION="v3.1.5"

    if [[ -e cosign.key ]]; then
        echo "cosign.key already exists - move it aside first; it is the key CI already signs with" >&2
        exit 1
    fi

    cosign=$(command -v cosign || true)
    if [[ -z "${cosign}" ]]; then
        cosign="output/bin/cosign"
        mkdir -p output/bin
        curl -fsSLo "${cosign}" "https://github.com/sigstore/cosign/releases/download/${COSIGN_VERSION}/cosign-linux-amd64"
        chmod +x "${cosign}"
    fi

    # no passphrase: `cosign sign --key env://…` cannot prompt inside CI
    COSIGN_PASSWORD='' "${cosign}" generate-key-pair

    echo
    echo "next: add the contents of cosign.key as the SIGNING_SECRET Actions secret"
    echo "      (Settings -> Secrets and variables -> Actions), then commit cosign.pub"

# Bootstrap dotfiles with chezmoi. The image ships the tool and a default source;
# the content is always someone's repo, never baked into the OS.
[group('Utility')]
dotfiles repo=env_var_or_default("DOTFILES_REPO", ""):
    #!/usr/bin/env bash
    set -euo pipefail

    # precedence: argument > DOTFILES_REPO > per-user file > image default
    if [[ -z "{{ repo }}" ]]; then
        for candidate in "${XDG_CONFIG_HOME:-$HOME/.config}/rubicon/dotfiles" /usr/share/rubicon/dotfiles.default; do
            [[ -r "${candidate}" ]] || continue
            repo="$(grep -vE '^\s*(#|$)' "${candidate}" | head -1)"
            [[ -n "${repo}" ]] && break
        done
    fi

    if [[ -z "{{ repo }}" ]]; then
        echo "no dotfiles repo configured - pass one, or write it to ~/.config/rubicon/dotfiles" >&2
        exit 1
    fi

    echo "Using ${repo}"
    chezmoi init --apply "${repo}"

# Runs shell check on all Bash scripts
lint:
    #!/usr/bin/env bash
    set -eoux pipefail
    # Check if shellcheck is installed
    if ! command -v shellcheck &> /dev/null; then
        echo "shellcheck could not be found. Please install it."
        exit 1
    fi
    # Run shellcheck on all Bash scripts
    find . -iname "*.sh" -type f -exec shellcheck "{}" ';'

# Runs shfmt on all Bash scripts
format:
    #!/usr/bin/env bash
    set -eoux pipefail
    # Check if shfmt is installed
    if ! command -v shfmt &> /dev/null; then
        echo "shfmt could not be found. Please install it."
        exit 1
    fi
    # Run shfmt on all Bash scripts
    find . -iname "*.sh" -type f -exec shfmt --write "{}" ';'

<p align="center">
  <img src="build_files/prebuild/logo.svg" alt="" width="128">
</p>

<h1 align="center">Rubicon OS</h1>

<p align="center">COSMIC on Fedora Atomic, built from containers.</p>

<p align="center">
  <a href="https://github.com/JRGruhnert/rubicon-os/actions/workflows/build.yml"><img src="https://github.com/JRGruhnert/rubicon-os/actions/workflows/build.yml/badge.svg?branch=main" alt="Build"></a>
  <img src="https://img.shields.io/badge/base-Fedora%20Atomic-294172?logo=fedora&logoColor=white" alt="Base">
  <img src="https://img.shields.io/badge/desktop-COSMIC-7b2fbe" alt="Desktop">
  <img src="https://img.shields.io/badge/status-personal%20use%20%C2%B7%20WIP-orange" alt="Status">
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-Apache--2.0-blue" alt="License"></a>
</p>

A personal [bootc](https://bootc.dev) image layered on Fedora COSMIC Atomic, along with a few personalized and default features, packages and Flatpaks.

## Features

- **Automatic sync** — Syncing with connected accounts by simply dropping files into the `~/Sync` folder. Uses [Syncthing](https://github.com/syncthing/syncthing) under the hood which runs as system service.
- **AI harness** — Runs the open-source [DeepSeek Harness](https://github.com/deepseek-ai/deepseek-harness) as always available system service.
- **Rubicon CLI** — one OS command for status and settings: `rubicon status`, `rubicon sync on|off`, `rubicon agent on|off`, `rubicon doctor`, `rubicon paths`
- **Dotfiles** — chezmoi wired in, with a starter source applied automatically at first login and `rubicon dotfiles --set <git-url>` to point the machine at a specific dotfile repo.
- **Customized branding and theming** — own name, icons, boot splash, wallpaper and dark theme.
- **Cosmic Applets** — Syncing and the AI-Harness can be toggled with GUI-Elements. Calls the according CLI commands.

## Usage

Install the ISO, or switch an existing bootc system:

```bash
sudo bootc switch ghcr.io/jrgruhnert/rubicon-os:latest
sudo bootc upgrade                # everything after that
```

> [!NOTE]
> Both services start at boot without a login and are toggled from the COSMIC panel applet (or
> `rubicon sync on|off` / `rubicon agent on|off`). Their ports are loopback-only and shared
> between local accounts, which is fine on a single-account machine. Syncthing's GUI has no
> password by default, so set one under _Actions → Settings → GUI_. For dotfiles, `chezmoi update` pulls and applies after the first login.

## Build

```bash
sudo dnf install -y image-builder    # once, for the ISO step
just build          # payload → localhost/rubicon-os:latest   (the OS that gets installed)
just build-live     # live image → rubicon-os-live:latest     (payload + installer, not published)
sudo just build-iso # → output/…generic-iso-x86_64.iso
just run-vm-iso     # boot the newest ISO: http://localhost:8006
```

For people that want to use this repo to setup their own OS. Signing the published image is a one-time setup:

```bash
just cosign-key     # writes cosign.key (gitignored) + cosign.pub; fetches cosign if it is missing
```

Paste the contents of `cosign.key` into the Actions secret (_Settings → Secrets and variables → Actions_) as `SIGNING_SECRET`, commit `cosign.pub`and then push to remote. CI signs every published image. It can be verfied with: `cosign verify --key cosign.pub ghcr.io/jrgruhnert/rubicon-os:latest` (alternative with your own image path).

## License

Apache-2.0, inherited from the Universal Blue image template.

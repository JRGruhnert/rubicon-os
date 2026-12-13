// SPDX-License-Identifier: Apache-2.0

//! `rubicon` — status and service helpers for Rubicon.
//!
//! Rootless by design: user services are started/stopped through the user manager,
//! and anything that needs root is printed for the user to run, never executed.

use std::env;
use std::path::PathBuf;
use std::process::Command;

use anyhow::{bail, Result};
use clap::{CommandFactory, Parser, Subcommand};

const SYNC_UNIT: &str = "rubicon-sync";
const AGENT_UNIT: &str = "rubicon-harness";
const DOTFILES_DEFAULT: &str = "/usr/share/rubicon/dotfiles.default";

#[derive(Parser)]
#[command(name = "rubicon", version, about = "Rubicon status and service helpers")]
struct Cli {
    #[command(subcommand)]
    command: Commands,
}

#[derive(Subcommand)]
enum Commands {
    /// Show service and image status
    Status,
    /// Start, stop or query the Syncthing user service
    Sync {
        #[command(subcommand)]
        action: Action,
    },
    /// Start, stop or query the DeepSeek Harness user service
    Agent {
        #[command(subcommand)]
        action: Action,
    },
    /// Apply dotfiles with chezmoi, or inspect/point the configured source
    Dotfiles {
        /// chezmoi source to apply, e.g. https://github.com/you/dotfiles.git
        url: Option<String>,
        /// Write this URL to ~/.config/rubicon/dotfiles (per-user override, survives upgrades)
        #[arg(long, value_name = "URL")]
        set: Option<String>,
        /// Show the configured source, where it came from, and what chezmoi sees
        #[arg(long)]
        info: bool,
        /// Accept prompt defaults instead of asking (used by the login-time unit)
        #[arg(long)]
        prompt_defaults: bool,
    },
    /// Where every config file, state directory and log lives
    Paths,
    /// Check that the expected pieces are in place
    Doctor,
    /// Print the upgrade command (does not run it)
    Upgrade,
    /// Print shell completions for the given shell
    #[command(hide = true)]
    Completions {
        shell: clap_complete::Shell,
    },
    /// Print the man page (used at image build time)
    #[command(hide = true)]
    Man,
}

#[derive(Subcommand)]
enum Action {
    On,
    Off,
    /// Print on/off and exit 0 when on, 1 when off
    Status,
}

fn main() -> Result<()> {
    let cli = Cli::parse();
    match cli.command {
        Commands::Status => status(),
        Commands::Sync { action } => service("sync", SYNC_UNIT, action),
        Commands::Agent { action } => service("agent", AGENT_UNIT, action),
        Commands::Dotfiles { url, set, info, prompt_defaults } => {
            if let Some(url) = set {
                dotfiles_set(&url)?;
            } else if info {
                dotfiles_info();
            } else {
                dotfiles(url, prompt_defaults)?;
            }
        }
        Commands::Paths => paths(),
        Commands::Doctor => doctor(),
        Commands::Upgrade => {
            println!("sudo bootc upgrade      # pull and stage the next image");
            println!("sudo bootc status       # what is deployed and what is staged");
        }
        Commands::Completions { shell } => {
            let mut cmd = Cli::command();
            clap_complete::generate(shell, &mut cmd, "rubicon", &mut std::io::stdout());
        }
        Commands::Man => {
            clap_mangen::Man::new(Cli::command()).render(&mut std::io::stdout())?;
        }
    }
    Ok(())
}

fn home() -> PathBuf {
    PathBuf::from(env::var("HOME").unwrap_or_else(|_| "/".into()))
}

/// The marker is what keeps a service off across logins; the unit drop-in checks it
/// with ConditionPathExists=!%h/.config/rubicon-<kind>-off
fn marker(kind: &str) -> PathBuf {
    home().join(".config").join(format!("rubicon-{kind}-off"))
}

fn is_active(unit: &str) -> bool {
    Command::new("systemctl")
        .args(["--user", "is-active", "--quiet", unit])
        .stderr(std::process::Stdio::null())
        .status()
        .map(|s| s.success())
        .unwrap_or(false)
}

fn service(kind: &str, unit: &str, action: Action) {
    match action {
        Action::Status => {
            let on = is_active(unit);
            println!("{}", if on { "on" } else { "off" });
            std::process::exit(if on { 0 } else { 1 });
        }
        Action::On | Action::Off => {
            let on = matches!(action, Action::On);
            let marker = marker(kind);
            if on {
                let _ = std::fs::remove_file(&marker);
            } else {
                let _ = std::fs::write(&marker, "off via rubicon\n");
            }
            let verb = if on { "start" } else { "stop" };
            let status = Command::new("systemctl")
                .args(["--user", verb, unit])
                .status();
            match status {
                Ok(s) if s.success() => println!("{unit}: {}", if on { "on" } else { "off" }),
                _ => {
                    eprintln!("failed to {verb} {unit}");
                    std::process::exit(1);
                }
            }
        }
    }
}

/// First hit wins: argument, DOTFILES_REPO, per-user file, image default.
fn resolve_dotfiles(arg: Option<String>) -> Option<(String, String)> {
    if let Some(url) = arg.filter(|u| !u.trim().is_empty()) {
        return Some((url.trim().to_string(), "argument".into()));
    }
    if let Ok(url) = env::var("DOTFILES_REPO") {
        if !url.trim().is_empty() {
            return Some((url.trim().to_string(), "DOTFILES_REPO".into()));
        }
    }
    let candidates = [
        (home().join(".config/rubicon/dotfiles"), "~/.config/rubicon/dotfiles"),
        (PathBuf::from(DOTFILES_DEFAULT), DOTFILES_DEFAULT),
    ];
    for (path, origin) in candidates {
        if let Ok(text) = std::fs::read_to_string(&path) {
            if let Some(url) = text
                .lines()
                .map(str::trim)
                .find(|l| !l.is_empty() && !l.starts_with('#'))
            {
                return Some((url.to_string(), origin.to_string()));
            }
        }
    }
    None
}

fn chezmoi_source() -> PathBuf {
    home().join(".local/share/chezmoi")
}

fn dotfiles_set(url: &str) -> Result<()> {
    let path = home().join(".config/rubicon/dotfiles");
    if let Some(dir) = path.parent() {
        let _ = std::fs::create_dir_all(dir);
    }
    std::fs::write(&path, format!("{}\n", url.trim()))
        .map_err(|e| anyhow::anyhow!("cannot write {}: {e}", path.display()))?;
    println!("wrote {url}");
    println!("  {}", path.display());
    println!("apply it with: rubicon dotfiles");
    Ok(())
}

fn dotfiles_info() {
    match resolve_dotfiles(None) {
        Some((url, origin)) => {
            println!("remote   {url}");
            println!("origin   {origin}");
        }
        None => println!("remote   (none configured)"),
    }
    let source = chezmoi_source();
    println!(
        "source   {} ({})",
        source.display(),
        if source.exists() { "initialised" } else { "not initialised" }
    );
    println!("config   {}", home().join(".config/chezmoi/chezmoi.toml").display());

    if source.exists() && which("chezmoi") {
        if let Some(drift) = run_capture("chezmoi", &["status"]) {
            let lines: Vec<&str> = drift.lines().filter(|l| !l.trim().is_empty()).collect();
            println!("drift    {}", if lines.is_empty() { "none".to_string() } else { format!("{} change(s)", lines.len()) });
            for line in lines.iter().take(10) {
                println!("         {line}");
            }
        }
        if let Some(managed) = run_capture("chezmoi", &["managed"]) {
            println!("managed  {} file(s)", managed.lines().filter(|l| !l.trim().is_empty()).count());
        }
    }

    println!("\nedit a file     chezmoi edit ~/.zshrc      (then: chezmoi apply)");
    println!("explore source  chezmoi cd                 ({})", source.display());
    println!("pull + apply    chezmoi update");
    println!("change remote   rubicon dotfiles --set <git-url>");
}

fn which(cmd: &str) -> bool {
    env::var_os("PATH").map_or(false, |paths| {
        env::split_paths(&paths).any(|p| p.join(cmd).exists())
    })
}

fn run_capture(cmd: &str, args: &[&str]) -> Option<String> {
    Command::new(cmd)
        .args(args)
        .stderr(std::process::Stdio::null())
        .output()
        .ok()
        .map(|o| String::from_utf8_lossy(&o.stdout).to_string())
}

fn paths() {
    let rows: [(&str, PathBuf, &str); 10] = [
        ("image", PathBuf::from("/usr/lib/os-release"), "IMAGE_ID / IMAGE_VERSION, bootc ref"),
        ("dotfiles remote", home().join(".config/rubicon/dotfiles"), "per-user chezmoi source override"),
        ("dotfiles default", PathBuf::from(DOTFILES_DEFAULT), "image-provided default source"),
        ("chezmoi source", chezmoi_source(), "the cloned dotfiles; edit here, then chezmoi apply"),
        ("chezmoi config", home().join(".config/chezmoi/chezmoi.toml"), "your name/email answers"),
        ("sync profile", home().join(".config/syncthing/config.xml"), "Syncthing device identity + pairing (GUI: 127.0.0.1:8384)"),
        ("agent state", home().join(".local/share/dsh"), "Harness credentials and sessions"),
        ("service toggles", home().join(".config"), "rubicon-sync-off / rubicon-agent-off markers"),
        ("sync folder", home().join("Sync"), "synced with your other devices"),
        ("fastfetch", PathBuf::from("/etc/fastfetch/config.jsonc"), "login art, image-managed"),
    ];
    println!("{:<16} {:<48} {}", "what", "where", "purpose");
    for (what, path, purpose) in rows {
        let mark = if path.exists() { "" } else { "  (absent)" };
        println!("{what:<16} {:<48} {purpose}{mark}", path.display());
    }
    println!("\nunits   systemctl --user status syncthing deepseek-harness");
    println!("logs    journalctl --user -u rubicon-sync -e");
    println!("image   bootc status");
}

fn dotfiles(url: Option<String>, prompt_defaults: bool) -> Result<()> {
    let Some((url, origin)) = resolve_dotfiles(url) else {
        bail!(
            "no dotfiles repo configured\n  \
             pass one:  rubicon dotfiles <git-url>\n  \
             or set:    DOTFILES_REPO\n  \
             or write:  ~/.config/rubicon/dotfiles"
        );
    };
    println!("Using {url}  (from {origin})");
    let mut args = vec!["init", "--apply"];
    if prompt_defaults {
        args.push("--promptDefaults");
    }
    args.push(&url);
    let status = Command::new("chezmoi").args(&args).status();
    if !matches!(status, Ok(s) if s.success()) {
        bail!("chezmoi init failed for {url}");
    }
    Ok(())
}

fn os_release(key: &str) -> Option<String> {
    let text = std::fs::read_to_string("/usr/lib/os-release").ok()?;
    text.lines().find_map(|line| {
        let (k, v) = line.split_once('=')?;
        (k == key).then(|| v.trim_matches('"').to_string())
    })
}

fn status() {
    println!("services");
    for (label, unit) in [("syncing", SYNC_UNIT), ("agent", AGENT_UNIT)] {
        let state = if is_active(unit) { "on" } else { "off" };
        println!("  {label:<10} {state}  ({unit}.service)");
    }

    println!("\nimage");
    let id = os_release("IMAGE_ID").unwrap_or_else(|| "?".into());
    let version = os_release("IMAGE_VERSION").unwrap_or_else(|| "?".into());
    println!("  {id} {version}");
    println!("  bootc status       # deployed / staged image");

    println!("\ndata");
    for (label, path) in [("sync folder", home().join("Sync")), ("agent state", home().join(".local/share/dsh"))] {
        let mark = if path.exists() { "present" } else { "missing" };
        println!("  {label:<12} {mark}  {}", path.display());
    }
}

fn check(ok: bool, label: &str, detail: &str) {
    println!("  [{}] {label:<28} {detail}", if ok { "ok" } else { "!!" });
}

fn doctor() {
    let user = env::var("USER").unwrap_or_default();
    let config = home().join(".config/syncthing/config.xml");
    let linger = Command::new("loginctl")
        .args(["show-user", &user, "--property=Linger", "--value"])
        .stderr(std::process::Stdio::null())
        .output()
        .ok()
        .map(|o| String::from_utf8_lossy(&o.stdout).trim() == "yes")
        .unwrap_or(false);
    let flatpaks = Command::new("flatpak")
        .args(["list", "--system", "--app", "--columns=application"])
        .stderr(std::process::Stdio::null())
        .output()
        .ok()
        .map(|o| String::from_utf8_lossy(&o.stdout).lines().count())
        .unwrap_or(0);
    let disk = Command::new("df")
        .args(["-h", "--output=avail", "/"])
        .stderr(std::process::Stdio::null())
        .output()
        .ok()
        .map(|o| String::from_utf8_lossy(&o.stdout).lines().nth(1).unwrap_or("?").trim().to_string())
        .unwrap_or_else(|| "?".into());

    println!("checks");
    check(linger, "user lingering", if linger { "services start at boot" } else { "run: loginctl enable-linger" });
    check(config.exists(), "sync profile seeded", &config.display().to_string());
    check(is_active(SYNC_UNIT), "sync service running", SYNC_UNIT);
    check(is_active(AGENT_UNIT), "agent service running", AGENT_UNIT);
    check(flatpaks > 0, "system flatpaks installed", &format!("{flatpaks} app(s)"));
    check(home().join("Sync").exists(), "sync folder", "~/Sync");
    let theme_ok = std::fs::read_to_string("/etc/plymouth/plymouthd.conf")
        .map(|t| t.contains("Theme=spinner"))
        .unwrap_or(false);
    check(theme_ok, "plymouth theme", "spinner + watermark");
    println!("\n  free on /: {disk}");
}

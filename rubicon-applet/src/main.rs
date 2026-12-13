// SPDX-License-Identifier: Apache-2.0

//! Panel applet: switches for the background services, plus shortcuts to their UIs.

use cosmic::iced::platform_specific::shell::wayland::commands::popup::{destroy_popup, get_popup};
use cosmic::iced::{window::Id, Limits};
use cosmic::prelude::*;
use cosmic::widget;
use std::path::PathBuf;
use std::process::Command;

#[derive(Default)]
pub struct AppModel {
    core: cosmic::Core,
    popup: Option<Id>,
    syncing: bool,
    agent: bool,
}

#[derive(Debug, Clone)]
pub enum Message {
    TogglePopup,
    PopupClosed(Id),
    ToggleSync(bool),
    ToggleAgent(bool),
    OpenSync,
    OpenSyncFolder,
    OpenAgent,
}

impl cosmic::Application for AppModel {
    type Executor = cosmic::executor::Default;
    type Flags = ();
    type Message = Message;

    const APP_ID: &'static str = "io.github.jrgruhnert.RubiconApplet";

    fn core(&self) -> &cosmic::Core {
        &self.core
    }

    fn core_mut(&mut self) -> &mut cosmic::Core {
        &mut self.core
    }

    fn init(core: cosmic::Core, _flags: ()) -> (Self, Task<cosmic::Action<Self::Message>>) {
        let syncing = sync_active();
        let agent = agent_active();
        (
            AppModel {
                core,
                popup: None,
                syncing,
                agent,
            },
            Task::none(),
        )
    }

    fn on_close_requested(&self, id: Id) -> Option<Message> {
        Some(Message::PopupClosed(id))
    }

    fn view(&self) -> Element<'_, Self::Message> {
        self.core
            .applet
            .icon_button("rubicon-logo")
            .on_press(Message::TogglePopup)
            .into()
    }

    fn view_window(&self, _id: Id) -> Element<'_, Self::Message> {
        let content = widget::list_column()
            .add(
                widget::settings::item::builder("Syncing").toggler(self.syncing, Message::ToggleSync),
            )
            .add(widget::settings::item(
                "Syncthing",
                widget::button::standard("Open")
                    .on_press_maybe(self.syncing.then_some(Message::OpenSync)),
            ))
            .add(
                widget::settings::item::builder("Agent").toggler(self.agent, Message::ToggleAgent),
            )
            .add(widget::settings::item(
                "Agent UI",
                widget::button::standard("Open")
                    .on_press_maybe(self.agent.then_some(Message::OpenAgent)),
            ))
            .add(widget::settings::item(
                "Sync folder",
                widget::button::standard("Open").on_press(Message::OpenSyncFolder),
            ));

        self.core.applet.popup_container(content).into()
    }

    fn update(&mut self, message: Self::Message) -> Task<cosmic::Action<Self::Message>> {
        match message {
            Message::TogglePopup => {
                self.syncing = sync_active();
                self.agent = agent_active();
                return if let Some(p) = self.popup.take() {
                    destroy_popup(p)
                } else {
                    let new_id = Id::unique();
                    self.popup.replace(new_id);
                    let mut settings = self.core.applet.get_popup_settings(
                        self.core.main_window_id().unwrap(),
                        new_id,
                        None,
                        None,
                        None,
                    );
                    settings.positioner.size_limits = Limits::NONE
                        .max_width(320.0)
                        .min_width(260.0)
                        .min_height(180.0);
                    get_popup(settings)
                };
            }
            Message::PopupClosed(id) => {
                if self.popup.as_ref() == Some(&id) {
                    self.popup = None;
                }
            }
            Message::OpenSync => spawn("xdg-open", &["http://127.0.0.1:8384"]),
            Message::ToggleSync(on) => {
                toggle("sync", on);
                self.syncing = on;
            }
            Message::ToggleAgent(on) => {
                toggle("agent", on);
                self.agent = on;
            }
            Message::OpenSyncFolder => {
                let dir = sync_dir().display().to_string();
                spawn("xdg-open", &[dir.as_str()])
            }
            Message::OpenAgent => spawn("xdg-open", &["http://127.0.0.1:3080"]),
        }

        Task::none()
    }

    fn style(&self) -> Option<cosmic::iced::theme::Style> {
        Some(cosmic::applet::style())
    }
}

fn spawn(command: &str, args: &[&str]) {
    let _ = Command::new(command).args(args).spawn();
}

fn home() -> PathBuf {
    PathBuf::from(std::env::var("HOME").unwrap_or_else(|_| ".".into()))
}

fn sync_dir() -> PathBuf {
    home().join("Sync")
}

// The state and toggle logic lives in the `rubicon` CLI, so the panel and the terminal
// can never disagree about what "off" means.
fn cli_state(kind: &str) -> bool {
    Command::new("rubicon")
        .args([kind, "status"])
        .stdout(std::process::Stdio::null())
        .stderr(std::process::Stdio::null())
        .status()
        .map(|s| s.success())
        .unwrap_or(false)
}

fn sync_active() -> bool {
    cli_state("sync")
}

fn agent_active() -> bool {
    cli_state("agent")
}

fn toggle(kind: &str, on: bool) {
    let action = if on { "on" } else { "off" };
    let _ = Command::new("rubicon").args([kind, action]).spawn();
}

fn main() -> cosmic::iced::Result {
    cosmic::applet::run::<AppModel>(())
}

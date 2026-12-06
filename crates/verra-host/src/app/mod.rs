//! Verra's local host settings. The capture process stays on its AppKit run loop.

mod qr;

use std::time::Duration;

use gpui_kit::component::button::{Button, ButtonVariants};
use gpui_kit::component::input::{Input, InputState};
use gpui_kit::component::{ActiveTheme, Disableable, Sizable, TitleBar, h_flex, v_flex};
use gpui_kit::prelude::*;
use gpui_kit::*;

use crate::{access, remote, settings, status};

pub fn open_app() {
    if let Ok(exe) = std::env::current_exe() {
        let _ = std::process::Command::new(exe).arg("app").spawn();
    }
}

pub fn run() -> anyhow::Result<()> {
    gpui_kit::application().run(|cx: &mut App| {
        gpui_kit::init(cx);
        cx.activate(true);
        // Work around a macOS 26/27 AppKit + GPUI teardown race where
        // `_NSTouchBarFinderObservation invalidate` throws an uncaught KVO
        // exception on `NSDisplayCycleFlush` after the settings window closes.
        // The settings window is an isolated subprocess with no unsaved state
        // on exit, so terminating immediately avoids the post-close flush crash.
        cx.on_window_closed(|cx, _| {
            if cx.windows().is_empty() {
                std::process::exit(0);
            }
        }).detach();
        cx.on_app_quit(|_| async {
            std::process::exit(0);
        }).detach();

        let options = WindowOptions {
            window_bounds: Some(WindowBounds::centered(size(px(640.), px(700.)), cx)),
            window_min_size: Some(size(px(510.), px(440.))),
            app_id: Some("com.verra.mac".into()),
            ..TitleBar::window_options()
        };
        gpui_kit::open_window(options, cx, |window, cx| {
            window.set_window_title("澄镜 · Verra");
            window.on_window_should_close(cx, |_, _| {
                std::process::exit(0);
            });
            cx.new(|cx| Panel::new(window, cx))
        }).expect("打开澄镜设置");
    });
    std::process::exit(0);
}

struct Panel {
    relay: Entity<InputState>,
    pair: Option<(String, u64)>,
    message: String,
    about: bool,
}

impl Panel {
    fn new(window: &mut Window, cx: &mut Context<Self>) -> Self {
        let address = settings::load().relay.unwrap_or_default();
        let relay = cx.new(|cx| {
            InputState::new(window, cx)
                .placeholder("https://verra.<你的子域名>.workers.dev")
                .default_value(address)
        });
        cx.spawn(async move |this, cx| loop {
            cx.background_executor().timer(Duration::from_secs(2)).await;
            if this.update(cx, |_, cx| cx.notify()).is_err() {
                break;
            }
        }).detach();
        Self { relay, pair: None, message: String::new(), about: false }
    }

    fn save_relay(&mut self, cx: &mut Context<Self>) {
        let value = self.relay.read(cx).value().to_string();
        let saved = (|| {
            anyhow::ensure!(!remote::enabled(), "请先关闭外网连接，再切换信令地址。");
            let mut config = settings::load();
            config.set("relay", value.trim())?;
            settings::save(&config)
        })();
        self.message = match saved {
            Ok(()) => "信令地址已保存。".into(),
            Err(error) => error.to_string(),
        };
        cx.notify();
    }

    fn pair(&mut self, cx: &mut Context<Self>) {
        let result = (|| -> anyhow::Result<_> {
            let status = status::read().filter(status::Status::is_fresh);
            anyhow::ensure!(status.is_some_and(|s| s.remote == "ready"), "请先开启外网连接，等待信令就绪。");
            let key = remote::HostKey::load_or_create()?;
            let scope = access::Scope { owner: true, ..Default::default() };
            let link = access::create_link(&access_file(), Duration::from_secs(24 * 3600), scope)?;
            Ok((remote::link_url(&key, &link.code), link.expires))
        })();
        match result {
            Ok(pair) => {
                self.pair = Some(pair);
                self.message = "用 iPad 扫码。已有主屏幕入口时，也可在澄镜中粘贴此配对链接。".into();
            }
            Err(error) => self.message = error.to_string(),
        }
        cx.notify();
    }
}

fn access_file() -> std::path::PathBuf {
    access::file_for(&crate::default_token_file())
}

impl Render for Panel {
    fn render(&mut self, _window: &mut Window, cx: &mut Context<Self>) -> impl IntoElement {
        let theme = cx.theme().clone();
        let status = status::read().filter(status::Status::is_fresh);
        let remoting = remote::enabled();
        let readiness = match status.as_ref().map(|s| s.remote.as_str()) {
            Some("ready") => "信令已连接",
            Some("connecting") => "正在连接信令",
            _ => "外网连接已关闭",
        };
        let checks = match &status {
            Some(s) => format!(
                "录屏 {} · 辅助功能 {}",
                if s.screen_recording { "已授权" } else { "待授权" },
                if s.accessibility { "已授权" } else { "待授权" },
            ),
            None => "主机未运行".into(),
        };
        let pair = self.pair.as_ref().filter(|(_, expires)| *expires > access::now() && remoting);
        let devices = access::list(&access_file());
        let title = |text| div().text_base().font_weight(FontWeight::SEMIBOLD).child(text);
        let card = || v_flex().gap_3().p_4().rounded(px(12.)).bg(theme.secondary);

        v_flex()
            .size_full()
            .bg(theme.background)
            .text_color(theme.foreground)
            .child(TitleBar::new())
            .child(div().id("verra-settings").flex_1().overflow_y_scroll().child(
                v_flex().gap_4().p_5()
                    .child(div().text_2xl().font_weight(FontWeight::SEMIBOLD).child("澄镜"))
                    .child(card().child(title("主机状态")).child(readiness).child(checks)
                        .child(Button::new("remote").small().label(if remoting { "关闭外网连接" } else { "开启外网连接" }).on_click(cx.listener(move |this, _, _, cx| {
                            this.message = match remote::set_enabled(!remoting) {
                                Ok(()) => if remoting { "外网连接已关闭。" } else { "正在连接信令。" }.into(),
                                Err(error) => error.to_string(),
                            };
                            if remoting { this.pair = None; }
                            cx.notify();
                        }))))
                    .child(card().child(title("配对 iPad"))
                        .child(Button::new("pair").primary().label("创建配对码")
                            .disabled(!status.as_ref().is_some_and(|s| s.remote == "ready"))
                            .on_click(cx.listener(|this, _, _, cx| this.pair(cx))))
                        .when_some(pair, |card, (url, _)| {
                            let url_to_copy = url.clone();
                            card.child(qr::qr(url, 224.))
                                .child(Button::new("copy-pair").small().label("复制配对链接")
                                    .on_click(move |_, _, cx| cx.write_to_clipboard(ClipboardItem::new_string(url_to_copy.clone()))))
                        }))
                    .child(card().child(title("已配对设备"))
                        .when(devices.is_empty(), |card| card.child("还没有已配对设备"))
                        .children(devices.into_iter().map(|device| {
                            let id = device.id;
                            h_flex().justify_between().gap_3().child(device.device)
                                .child(Button::new(SharedString::from(format!("revoke-{id}"))).small().label("撤销")
                                    .on_click(cx.listener(move |this, _, _, cx| {
                                        this.message = match access::revoke(&access_file(), &id) {
                                            Ok(true) => "设备已撤销。".into(),
                                            Ok(false) => "设备已失效。".into(),
                                            Err(error) => error.to_string(),
                                        };
                                        cx.notify();
                                    })))
                        })))
                    .child(card().child(title("设置"))
                        .child(h_flex().gap_2().child(div().flex_1().child(Input::new(&self.relay)))
                            .child(Button::new("save-relay").small().label("保存信令地址")
                                .on_click(cx.listener(|this, _, _, cx| this.save_relay(cx)))))
                        .child(h_flex().gap_2()
                            .child(Button::new("login-start").small().label(if crate::agent::is_installed() { "取消登录时启动" } else { "登录时启动" })
                                .on_click(cx.listener(|this, _, _, cx| {
                                    let result = crate::agent::configure_at_login(!crate::agent::is_installed());
                                    this.message = match result {
                                        Ok(()) => "登录启动设置已更新。".into(),
                                        Err(error) => error.to_string(),
                                    };
                                    cx.notify();
                                })))
                            .child(Button::new("about").small().label("关于澄镜").on_click(cx.listener(|this, _, _, cx| {
                                this.about = !this.about;
                                cx.notify();
                            }))))
                        .when(self.about, |card| card.child(format!("Verra {} · 基于 Glass（MIT），感谢 Nathan Tarasiuk。许可全文见安装包。", crate::update::CURRENT))))
                    .when(!self.message.is_empty(), |panel| panel.child(self.message.clone())),
            ))
    }
}

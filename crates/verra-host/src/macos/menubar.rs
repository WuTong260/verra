//! The Glass menu bar icon: a screen sharing symbol (with a count) while anyone is viewing
//! this Mac, badged while a permission is missing, and a menu listing who, with controls to
//! end it. Runs the app's main thread; the host itself runs on a background tokio runtime.

use std::cell::RefCell;

use dispatch2::DispatchQueue;
use objc2::rc::Retained;
use objc2::runtime::{AnyObject, NSObject, NSObjectProtocol};
use objc2::{MainThreadMarker, MainThreadOnly, define_class, msg_send, sel};
use objc2_app_kit::{
    NSApplication, NSApplicationActivationPolicy, NSImage, NSMenu, NSMenuItem, NSStatusBar,
    NSStatusItem, NSVariableStatusItemLength,
};
use objc2_foundation::{NSString, ns_string};

use crate::viewers::{self, Viewer};

define_class!(
    #[unsafe(super(NSObject))]
    #[thread_kind = MainThreadOnly]
    #[name = "VerraMenuTarget"]
    struct MenuTarget;

    unsafe impl NSObjectProtocol for MenuTarget {}

    impl MenuTarget {
        #[unsafe(method(openApp:))]
        fn open_app(&self, _sender: Option<&AnyObject>) {
            crate::app::open_app();
        }

        #[unsafe(method(quitGlass:))]
        fn quit_glass(&self, _sender: Option<&AnyObject>) {
            // A clean exit: the login item restarts Glass only after a crash, so it stays
            // quit until the next login (or `glass setup`). Viewers see it disconnect.
            tracing::info!("quit from the menu bar");
            viewers::disconnect_all();
            std::thread::sleep(std::time::Duration::from_millis(200));
            std::process::exit(0);
        }

        #[unsafe(method(fixScreenRecording:))]
        fn fix_screen_recording(&self, _sender: Option<&AnyObject>) {
            super::permissions::open_pane(super::permissions::SCREEN_RECORDING_PANE);
        }

        #[unsafe(method(fixAccessibility:))]
        fn fix_accessibility(&self, _sender: Option<&AnyObject>) {
            super::permissions::open_pane(super::permissions::ACCESSIBILITY_PANE);
        }

        #[unsafe(method(disconnectViewer:))]
        fn disconnect_viewer(&self, sender: Option<&AnyObject>) {
            let Some(item) = sender.and_then(|s| s.downcast_ref::<NSMenuItem>()) else { return };
            viewers::disconnect(item.tag() as u64);
        }

    }
);

impl MenuTarget {
    fn new(mtm: MainThreadMarker) -> Retained<Self> {
        let this = Self::alloc(mtm).set_ivars(());
        unsafe { msg_send![super(this), init] }
    }
}

struct Ui {
    item: Retained<NSStatusItem>,
    target: Retained<MenuTarget>,
}

/// What the menu shows besides the viewers.
#[derive(Clone, PartialEq)]
struct State {
    screen_recording: bool,
    accessibility: bool,
    remote: &'static str,
}

impl State {
    fn now() -> Self {
        // Before the host writes its first status, assume nothing is missing.
        let status = crate::status::current();
        Self {
            screen_recording: status.as_ref().is_none_or(|s| s.screen_recording),
            accessibility: status.as_ref().is_none_or(|s| s.accessibility),
            remote: crate::remote::state(),
        }
    }

    fn missing_permission(&self) -> bool {
        !self.screen_recording || !self.accessibility
    }
}

thread_local! { static UI: RefCell<Option<Ui>> = const { RefCell::new(None) }; }

/// Shows the icon and runs the app on this (the main) thread. Never returns.
pub fn run(rt: tokio::runtime::Handle) -> ! {
    let mtm = MainThreadMarker::new().expect("the menu bar runs on the main thread");
    let app = NSApplication::sharedApplication(mtm);
    // A menu bar item only: no Dock icon, no menu bar of its own.
    app.setActivationPolicy(NSApplicationActivationPolicy::Accessory);
    let item = NSStatusBar::systemStatusBar().statusItemWithLength(NSVariableStatusItemLength);
    let target = MenuTarget::new(mtm);
    UI.with(|ui| *ui.borrow_mut() = Some(Ui { item, target }));
    refresh(&viewers::subscribe().borrow().clone(), &State::now());
    // Viewers' drawings, shown on this Mac.
    super::overlay::start(&rt);

    // Redraw when viewers come and go, when permissions or updates change (checked every
    // few seconds), and each minute (for the "3 min" labels).
    rt.spawn(async {
        let mut rx = viewers::subscribe();
        let mut tick = tokio::time::interval(std::time::Duration::from_secs(5));
        let mut shown = State::now();
        let mut ticks = 0u32;
        loop {
            tokio::select! {
                changed = rx.changed() => if changed.is_err() { return },
                _ = tick.tick() => {
                    ticks += 1;
                    let state = State::now();
                    if state == shown && ticks % 12 != 0 {
                        continue;
                    }
                    shown = state;
                }
            }
            refresh_now();
        }
    });
    app.run();
    std::process::exit(0)
}

/// Redraws on the main thread with the current viewers.
fn refresh_now() {
    let list = viewers::subscribe().borrow().clone();
    let state = State::now();
    DispatchQueue::main().exec_async(move || refresh(&list, &state));
}

fn refresh(list: &[Viewer], state: &State) {
    let Some(mtm) = MainThreadMarker::new() else {
        return;
    };
    UI.with(|ui| {
        let ui = ui.borrow();
        let Some(ui) = ui.as_ref() else { return };
        let viewing = !list.is_empty();
        if let Some(button) = ui.item.button(mtm) {
            // Badged while a permission is missing, so it's noticed before someone connects;
            // macOS's screen sharing symbol, with a count, while anyone is viewing. Always a
            // plain template image: a contentTintColor renders status items black (FB8530353),
            // which vanishes on a dark menu bar.
            let symbol = if state.missing_permission() {
                ns_string!("display.trianglebadge.exclamationmark")
            } else if viewing {
                ns_string!("rectangle.inset.filled.and.person.filled")
            } else {
                ns_string!("display")
            };
            let image = NSImage::imageWithSystemSymbolName_accessibilityDescription(
                symbol,
                Some(ns_string!("澄镜")),
            );
            if let Some(image) = &image {
                image.setTemplate(true);
            }
            button.setImage(image.as_deref());
            let title = if viewing {
                format!(" {}", list.len())
            } else {
                String::new()
            };
            button.setTitle(&NSString::from_str(&title));
            let tip = if viewing {
                format!("澄镜 · {} 台设备已连接", list.len())
            } else if state.missing_permission() {
                "澄镜 · 需要系统授权".to_string()
            } else {
                "澄镜 · 无远控会话".to_string()
            };
            button.setToolTip(Some(&NSString::from_str(&tip)));
        }
        ui.item.setMenu(Some(&menu(mtm, &ui.target, list, state)));
    });
}

fn menu(
    mtm: MainThreadMarker,
    target: &MenuTarget,
    list: &[Viewer],
    state: &State,
) -> Retained<NSMenu> {
    let menu = NSMenu::new(mtm);
    menu.setAutoenablesItems(false);
    let label = |text: &str| {
        let item = item(mtm, text, None, target);
        item.setEnabled(false);
        item
    };
    menu.addItem(&label(&format!("澄镜 · Verra {}", crate::update::CURRENT)));
    menu.addItem(&item(mtm, "打开澄镜…", Some(sel!(openApp:)), target));
    menu.addItem(&NSMenuItem::separatorItem(mtm));
    if !state.screen_recording {
        menu.addItem(&item(mtm, "授予录屏权限…", Some(sel!(fixScreenRecording:)), target));
    }
    if !state.accessibility {
        menu.addItem(&item(mtm, "授予辅助功能权限…", Some(sel!(fixAccessibility:)), target));
    }
    let remote = match state.remote {
        "ready" => "信令已连接",
        "connecting" => "正在连接信令",
        _ => "外网连接已关闭",
    };
    menu.addItem(&label(remote));
    if list.is_empty() {
        menu.addItem(&label("没有远控会话"));
    } else {
        menu.addItem(&label(&format!("在线设备 · {}", list.len())));
        for viewer in list {
            let row = item(
                mtm, &format!("断开 {}", viewer.describe()), Some(sel!(disconnectViewer:)), target,
            );
            row.setTag(viewer.id as isize);
            menu.addItem(&row);
        }
    }
    menu.addItem(&NSMenuItem::separatorItem(mtm));
    menu.addItem(&item(mtm, "退出澄镜", Some(sel!(quitGlass:)), target));
    menu
}

fn item(
    mtm: MainThreadMarker,
    title: &str,
    action: Option<objc2::runtime::Sel>,
    target: &MenuTarget,
) -> Retained<NSMenuItem> {
    let item = unsafe {
        NSMenuItem::initWithTitle_action_keyEquivalent(
            NSMenuItem::alloc(mtm),
            &NSString::from_str(title),
            action,
            ns_string!(""),
        )
    };
    if action.is_some() {
        unsafe { item.setTarget(Some(target)) };
    }
    item
}

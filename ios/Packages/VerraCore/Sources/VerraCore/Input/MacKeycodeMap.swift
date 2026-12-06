import Foundation

/// macOS virtual keycodes (`kVK_*` from HIToolbox/Events.h) and USB HID usage mapping
/// (`UIKeyboardHIDUsage.rawValue`) matching `verra/web/keymap.js`.
public enum MacKeycode {
    public static let a: UInt16 = 0x00
    public static let s: UInt16 = 0x01
    public static let d: UInt16 = 0x02
    public static let f: UInt16 = 0x03
    public static let h: UInt16 = 0x04
    public static let g: UInt16 = 0x05
    public static let z: UInt16 = 0x06
    public static let x: UInt16 = 0x07
    public static let c: UInt16 = 0x08
    public static let v: UInt16 = 0x09
    public static let b: UInt16 = 0x0B
    public static let q: UInt16 = 0x0C
    public static let w: UInt16 = 0x0D
    public static let e: UInt16 = 0x0E
    public static let r: UInt16 = 0x0F
    public static let y: UInt16 = 0x10
    public static let t: UInt16 = 0x11
    public static let digit1: UInt16 = 0x12
    public static let digit2: UInt16 = 0x13
    public static let digit3: UInt16 = 0x14
    public static let digit4: UInt16 = 0x15
    public static let digit6: UInt16 = 0x16
    public static let digit5: UInt16 = 0x17
    public static let equal: UInt16 = 0x18
    public static let digit9: UInt16 = 0x19
    public static let digit7: UInt16 = 0x1A
    public static let minus: UInt16 = 0x1B
    public static let digit8: UInt16 = 0x1C
    public static let digit0: UInt16 = 0x1D
    public static let rightBracket: UInt16 = 0x1E
    public static let o: UInt16 = 0x1F
    public static let u: UInt16 = 0x20
    public static let leftBracket: UInt16 = 0x21
    public static let i: UInt16 = 0x22
    public static let p: UInt16 = 0x23
    public static let returnKey: UInt16 = 0x24
    public static let l: UInt16 = 0x25
    public static let j: UInt16 = 0x26
    public static let quote: UInt16 = 0x27
    public static let k: UInt16 = 0x28
    public static let semicolon: UInt16 = 0x29
    public static let backslash: UInt16 = 0x2A
    public static let comma: UInt16 = 0x2B
    public static let slash: UInt16 = 0x2C
    public static let n: UInt16 = 0x2D
    public static let m: UInt16 = 0x2E
    public static let period: UInt16 = 0x2F
    public static let tab: UInt16 = 0x30
    public static let space: UInt16 = 0x31
    public static let grave: UInt16 = 0x32
    public static let delete: UInt16 = 0x33
    public static let escape: UInt16 = 0x35
    public static let rightCommand: UInt16 = 0x36
    public static let command: UInt16 = 0x37
    public static let shift: UInt16 = 0x38
    public static let capsLock: UInt16 = 0x39
    public static let option: UInt16 = 0x3A
    public static let control: UInt16 = 0x3B
    public static let rightShift: UInt16 = 0x3C
    public static let rightOption: UInt16 = 0x3D
    public static let rightControl: UInt16 = 0x3E
    public static let forwardDelete: UInt16 = 0x75
    public static let leftArrow: UInt16 = 0x7B
    public static let rightArrow: UInt16 = 0x7C
    public static let downArrow: UInt16 = 0x7D
    public static let upArrow: UInt16 = 0x7E
    public static let home: UInt16 = 0x73
    public static let pageUp: UInt16 = 0x74
    public static let end: UInt16 = 0x77
    public static let pageDown: UInt16 = 0x79

    /// Maps USB HID Keyboard Usage ID (`UIKeyboardHIDUsage.rawValue`) to macOS `kVK_*`.
    public static func fromHIDUsage(_ usage: Int) -> UInt16? {
        hidToMac[usage]
    }

    private static let hidToMac: [Int: UInt16] = [
        0x04: a, 0x05: b, 0x06: c, 0x07: d, 0x08: e, 0x09: f, 0x0A: g, 0x0B: h,
        0x0C: i, 0x0D: j, 0x0E: k, 0x0F: l, 0x10: m, 0x11: n, 0x12: o, 0x13: p,
        0x14: q, 0x15: r, 0x16: s, 0x17: t, 0x18: u, 0x19: v, 0x1A: w, 0x1B: x,
        0x1C: y, 0x1D: z,
        0x1E: digit1, 0x1F: digit2, 0x20: digit3, 0x21: digit4, 0x22: digit5,
        0x23: digit6, 0x24: digit7, 0x25: digit8, 0x26: digit9, 0x27: digit0,
        0x28: returnKey, 0x29: escape, 0x2A: delete, 0x2B: tab, 0x2C: space,
        0x2D: minus, 0x2E: equal, 0x2F: leftBracket, 0x30: rightBracket,
        0x31: backslash, 0x33: semicolon, 0x34: quote, 0x35: grave,
        0x36: comma, 0x37: period, 0x38: slash, 0x39: capsLock,
        0x4A: home, 0x4B: pageUp, 0x4C: forwardDelete, 0x4D: end, 0x4E: pageDown,
        0x4F: rightArrow, 0x50: leftArrow, 0x51: downArrow, 0x52: upArrow,
        0xE0: control, 0xE1: shift, 0xE2: option, 0xE3: command,
        0xE4: rightControl, 0xE5: rightShift, 0xE6: rightOption, 0xE7: rightCommand,
    ]
}

/// Predefined one-tap macOS shortcuts tailored for iPad without an external keyboard.
public struct MacShortcut: Identifiable, Equatable, Sendable {
    public let id: String
    public let title: String
    public let badge: String
    public let keycodes: [UInt16]

    public init(id: String, title: String, badge: String, keycodes: [UInt16]) {
        self.id = id
        self.title = title
        self.badge = badge
        self.keycodes = keycodes
    }

    public static var presets: [MacShortcut] {
        [
            MacShortcut(id: "esc", title: "Esc", badge: "Esc", keycodes: [MacKeycode.escape]),
            MacShortcut(id: "copy", title: VerraL10n.tr("复制", "Copy"), badge: "⌘C", keycodes: [MacKeycode.command, MacKeycode.c]),
            MacShortcut(id: "paste", title: VerraL10n.tr("粘贴", "Paste"), badge: "⌘V", keycodes: [MacKeycode.command, MacKeycode.v]),
            MacShortcut(id: "undo", title: VerraL10n.tr("撤销", "Undo"), badge: "⌘Z", keycodes: [MacKeycode.command, MacKeycode.z]),
            MacShortcut(id: "appSwitch", title: VerraL10n.tr("切换应用", "Switch App"), badge: "⌘Tab", keycodes: [MacKeycode.command, MacKeycode.tab]),
            MacShortcut(id: "spotlight", title: VerraL10n.tr("聚焦搜索", "Spotlight"), badge: "⌘Space", keycodes: [MacKeycode.command, MacKeycode.space]),
            MacShortcut(id: "missionControl", title: VerraL10n.tr("调度中心", "Mission Control"), badge: "⌃↑", keycodes: [MacKeycode.control, MacKeycode.upArrow]),
            MacShortcut(id: "closeWindow", title: VerraL10n.tr("关闭窗口", "Close Window"), badge: "⌘W", keycodes: [MacKeycode.command, MacKeycode.w]),
            MacShortcut(id: "enter", title: VerraL10n.tr("回车", "Return"), badge: "↵", keycodes: [MacKeycode.returnKey]),
            MacShortcut(id: "backspace", title: VerraL10n.tr("退格", "Delete"), badge: "⌫", keycodes: [MacKeycode.delete]),
        ]
    }

    /// Generates press-then-release sequence for `keycodes`.
    public func inputEvents() -> [InputEvent] {
        keycodes.map { .keyDown(keycode: $0) } + keycodes.reversed().map { .keyUp(keycode: $0) }
    }
}

import Foundation

/// Pure, deterministic display sorting, bilingual naming, and cycling helpers shared
/// between `VerraPad` UI and `VerraCoreTests`.
public enum DisplayPickerHelper: Sendable {
    /// Stable display order: `main` first, then left-to-right (`x`), top-to-bottom (`y`), then `id`.
    public static func sortedDisplays(_ displays: [DisplayInfo]) -> [DisplayInfo] {
        displays.sorted { lhs, rhs in
            if lhs.main != rhs.main {
                return lhs.main && !rhs.main
            }
            if lhs.x != rhs.x {
                return lhs.x < rhs.x
            }
            if lhs.y != rhs.y {
                return lhs.y < rhs.y
            }
            return lhs.id < rhs.id
        }
    }

    /// Resolves the currently active display ID: prefers the first live video stream,
    /// falling back to the main display or the first available display.
    public static func activeDisplayId(displays: [DisplayInfo], streams: [DisplayInfo]) -> UInt32? {
        if let streamId = streams.first?.id {
            return streamId
        }
        let sorted = sortedDisplays(displays)
        return sorted.first(where: \.main)?.id ?? sorted.first?.id
    }

    /// Returns the next display ID in stable sorted order for one-tap cycling,
    /// or `nil` when fewer than 2 displays exist.
    public static func nextDisplayId(displays: [DisplayInfo], currentStreamId: UInt32?) -> UInt32? {
        let sorted = sortedDisplays(displays)
        guard sorted.count > 1 else { return nil }
        guard let currentStreamId else {
            return sorted[1].id
        }
        guard let currentIndex = sorted.firstIndex(where: { $0.id == currentStreamId }) else {
            return sorted[0].id
        }
        return sorted[(currentIndex + 1) % sorted.count].id
    }

    /// Generates a human-friendly bilingual label for a display given the full display list.
    public static func label(
        for display: DisplayInfo,
        in displays: [DisplayInfo],
        isZh: Bool = VerraL10n.isZh
    ) -> String {
        let sorted = sortedDisplays(displays)
        let index = sorted.firstIndex(where: { $0.id == display.id }) ?? 0
        if display.builtin {
            return isZh ? "内建显示器" : "Built-in Display"
        }
        if display.main {
            return isZh ? "主显示器" : "Main Display"
        }
        let ordinal = index + 1
        return isZh ? "外接显示器 \(ordinal)" : "External Display \(ordinal)"
    }

    /// Compact pixel resolution string, e.g. `2560×1440`.
    public static func resolutionText(for display: DisplayInfo) -> String {
        "\(display.width)×\(display.height)"
    }

    /// Detailed resolution string including logical point size when HiDPI / Retina scaling applies.
    public static func detailText(
        for display: DisplayInfo,
        isZh: Bool = VerraL10n.isZh
    ) -> String {
        let px = resolutionText(for: display)
        let ptW = Int(display.pointsWidth.rounded())
        let ptH = Int(display.pointsHeight.rounded())
        var parts: [String] = []
        if ptW > 0, ptH > 0, (ptW != display.width || ptH != display.height) {
            parts.append("\(px) (\(ptW)×\(ptH) pt)")
        } else {
            parts.append(px)
        }
        if display.main && display.builtin {
            parts.append(isZh ? "主屏" : "Main")
        }
        return parts.joined(separator: " | ")
    }

    /// Bilingual toast copy shown after switching active display.
    public static func switchedToast(
        for display: DisplayInfo,
        in displays: [DisplayInfo],
        isZh: Bool = VerraL10n.isZh
    ) -> String {
        let name = label(for: display, in: displays, isZh: isZh)
        let res = resolutionText(for: display)
        return isZh ? "已切换至 \(name) (\(res))" : "Switched to \(name) (\(res))"
    }
}

import Foundation

public enum DisplayMode: String, Codable, CaseIterable, Sendable {
    case fit      // 适配本机：按 iPad 物理分辨率创建 2× HiDPI 虚拟屏（暂关 Mac 物理屏）
    case mirror   // 镜像主机物理显示器
    case extend   // 作为 Mac 的第二块扩展屏
}

public enum TouchMode: String, Codable, CaseIterable, Sendable {
    case direct    // 直点触控（适合手指点按与 Apple Pencil 书写）
    case trackpad  // 虚拟触控板（适合精细光标与办公）
}

public struct PixelSize: Equatable, Sendable {
    public let width: UInt32
    public let height: UInt32

    public init(width: UInt32, height: UInt32) {
        self.width = width
        self.height = height
    }

    public var array: [UInt32] { [width, height] }
}

/// Display resolution calculation & coordinate normalization matching `verra/web/main.js`.
public enum DisplayGeometry {
    /// Calculates the 4-pixel-aligned host virtual display pixel dimensions matching
    /// `fitArea()` in `verra/web/main.js` (bounded to `[640..7680, 480..4320]`).
    public static func fitArea(widthPx: Double, heightPx: Double) -> PixelSize? {
        guard widthPx > 0, heightPx > 0, widthPx.isFinite, heightPx.isFinite else {
            return nil
        }
        let minScale = max(640.0 / widthPx, 480.0 / heightPx)
        let maxScale = min(7680.0 / widthPx, 4320.0 / heightPx)
        guard minScale <= maxScale else { return nil }
        let scale = max(minScale, min(1.0, maxScale))
        let w = UInt32(max(4, Int((widthPx * scale / 4.0).rounded()) * 4))
        let h = UInt32(max(4, Int((heightPx * scale / 4.0).rounded()) * 4))
        return PixelSize(width: w, height: h)
    }

    /// Normalizes a touch/pointer location inside a letterboxed/aspect-fit video rect
    /// to `(x, y)` in `0.0...1.0`.
    public static func normalizePoint(
        x: Double,
        y: Double,
        videoRectX: Double,
        videoRectY: Double,
        videoRectWidth: Double,
        videoRectHeight: Double
    ) -> (x: Float, y: Float)? {
        guard videoRectWidth > 0, videoRectHeight > 0 else { return nil }
        let nx = max(0.0, min(1.0, (x - videoRectX) / videoRectWidth))
        let ny = max(0.0, min(1.0, (y - videoRectY) / videoRectHeight))
        return (Float(nx), Float(ny))
    }

    /// Computes aspect-fit frame of a `contentWidth × contentHeight` video inside a container.
    public static func aspectFitRect(
        contentWidth: Double,
        contentHeight: Double,
        containerWidth: Double,
        containerHeight: Double
    ) -> (x: Double, y: Double, width: Double, height: Double) {
        guard contentWidth > 0, contentHeight > 0, containerWidth > 0, containerHeight > 0 else {
            return (0, 0, containerWidth, containerHeight)
        }
        let contentAspect = contentWidth / contentHeight
        let containerAspect = containerWidth / containerHeight
        if contentAspect > containerAspect {
            let h = containerWidth / contentAspect
            return (0, (containerHeight - h) / 2.0, containerWidth, h)
        } else {
            let w = containerHeight * contentAspect
            return ((containerWidth - w) / 2.0, 0, w, containerHeight)
        }
    }
}

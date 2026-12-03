import Foundation

/// Converts Apple Pencil / Apple Pencil Pro UIKit geometry (`altitudeAngle`,
/// `azimuthUnitVector`, `force`, `rollAngle`) into `verra-proto` pen fields.
public enum PencilMath {
    /// Converts `altitude` (radians, `0` flat to `π/2` perpendicular) and unit azimuth
    /// vector `(dx, dy)` in screen space into macOS/W3C tilt angles in degrees `(-90...90)`.
    public static func tiltDegrees(
        altitudeRadians: Double,
        azimuthDX: Double,
        azimuthDY: Double
    ) -> (tiltX: Int8, tiltY: Int8) {
        let clampedAlt = max(0.0, min(Double.pi / 2.0, altitudeRadians))
        let sinAlt = sin(clampedAlt)
        let cosAlt = cos(clampedAlt)

        let rawX = atan2(cosAlt * azimuthDX, max(sinAlt, 1e-6)) * 180.0 / Double.pi
        let rawY = atan2(cosAlt * azimuthDY, max(sinAlt, 1e-6)) * 180.0 / Double.pi

        let tx = Int8(max(-90, min(90, Int(rawX.rounded()))))
        let ty = Int8(max(-90, min(90, Int(rawY.rounded()))))
        return (tx, ty)
    }

    /// Normalizes UIKit `force / maximumPossibleForce` into `0.0...1.0`.
    public static func normalizedPressure(force: Double, maximumPossibleForce: Double) -> Float {
        guard maximumPossibleForce > 0, force.isFinite, maximumPossibleForce.isFinite else {
            return 0
        }
        return Float(max(0.0, min(1.0, force / maximumPossibleForce)))
    }

    /// Converts Apple Pencil Pro `rollAngle` (radians) into `0..<360` degrees for `InputEvent.pen.twist`.
    public static func barrelRollDegrees(rollAngleRadians: Double) -> Float {
        guard rollAngleRadians.isFinite else { return 0 }
        var deg = (rollAngleRadians * 180.0 / Double.pi).truncatingRemainder(dividingBy: 360.0)
        if deg < 0 { deg += 360.0 }
        return Float(deg)
    }
}

import Foundation

/// Display state of the minimal horizon level tick in the viewfinder.
public enum HorizonLevelState: Equatable, Sendable {
    case hidden
    case tilted(degrees: Double)
    case level
}

/// Computes portrait roll angle from CoreMotion gravity and maps it to minimal level states.
public enum HorizonMath: Sendable {
    public static let levelToleranceDegrees: Double = 1.5
    public static let visibleRangeDegrees: Double = 12.0
    public static let minPlanarGravity: Double = 0.35

    public static func rollDegreesFromGravity(x: Double, y: Double) -> Double {
        atan2(x, -y) * 180.0 / .pi
    }

    public static func state(gravityX x: Double, gravityY y: Double, gravityZ z: Double) -> HorizonLevelState {
        guard hypot(x, y) >= minPlanarGravity, abs(z) <= 0.90 else {
            return .hidden
        }
        return state(rollDegrees: rollDegreesFromGravity(x: x, y: y))
    }

    public static func state(rollDegrees: Double) -> HorizonLevelState {
        let absAngle = abs(rollDegrees)
        if absAngle <= levelToleranceDegrees {
            return .level
        }
        if absAngle <= visibleRangeDegrees {
            return .tilted(degrees: rollDegrees)
        }
        return .hidden
    }
}

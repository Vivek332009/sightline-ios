import CoreMotion
import Foundation
import Observation
import VivekcamCore

/// Tracks device angular rotation (for `✨` cache invalidation, live 3D lock aiming, and horizon level state).
@MainActor
@Observable
public final class MotionTracker {
    private let manager = CMMotionManager()
    private var anchorQuaternion: CMQuaternion?
    private var lockAnchorQuaternion: CMQuaternion?
    public private(set) var horizonState: HorizonLevelState = .hidden
    public private(set) var lockScreenOffset: CGSize = .zero
    private var lockBaseDisplayZoom: CGFloat = 0.5

    public init() {}

    public func start() {
        guard manager.isDeviceMotionAvailable, !manager.isDeviceMotionActive else { return }
        manager.deviceMotionUpdateInterval = 1.0 / 60.0
        manager.startDeviceMotionUpdates(to: .main) { [weak self] motion, _ in
            guard let motion else { return }
            MainActor.assumeIsolated {
                guard let self, self.manager.isDeviceMotionActive else { return }
                let nextState = HorizonMath.state(
                    gravityX: motion.gravity.x,
                    gravityY: motion.gravity.y,
                    gravityZ: motion.gravity.z
                )
                let shouldUpdate: Bool
                switch (self.horizonState, nextState) {
                case (.tilted(let oldDeg), .tilted(let newDeg)):
                    shouldUpdate = abs(newDeg - oldDeg) >= 0.2
                case (let oldState, let newState):
                    shouldUpdate = oldState != newState
                }
                if shouldUpdate {
                    self.horizonState = nextState
                }
                self.updateLockOffset(current: motion.attitude.quaternion)
            }
        }
    }

    public func stop() {
        if manager.isDeviceMotionActive {
            manager.stopDeviceMotionUpdates()
        }
        anchorQuaternion = nil
        lockAnchorQuaternion = nil
        lockScreenOffset = .zero
        horizonState = .hidden
    }

    public func markScanAnchor() {
        anchorQuaternion = manager.deviceMotion?.attitude.quaternion
    }

    public func markLockAnchor(baseDisplayZoom: CGFloat) {
        lockAnchorQuaternion = manager.deviceMotion?.attitude.quaternion
        lockBaseDisplayZoom = max(baseDisplayZoom, 0.5)
        lockScreenOffset = .zero
    }

    public func clearLockAnchor() {
        lockAnchorQuaternion = nil
        lockScreenOffset = .zero
    }

    private func updateLockOffset(current: CMQuaternion) {
        guard let anchor = lockAnchorQuaternion else {
            if lockScreenOffset != .zero { lockScreenOffset = .zero }
            return
        }
        // Relative quaternion q_rel = conjugate(anchor) * current
        let ax = -anchor.x, ay = -anchor.y, az = -anchor.z, aw = anchor.w
        let bx = current.x, by = current.y, bz = current.z, bw = current.w

        let rx = aw * bx + ax * bw + ay * bz - az * by
        let ry = aw * by - ax * bz + ay * bw + az * bx
        let rz = aw * bz + ax * by - ay * bx + az * bw
        let rw = aw * bw - ax * bx - ay * by - az * bz

        // Extract portrait-frame small-angle pitch (X) and yaw (Y)
        let sinPitch = max(-1.0, min(1.0, 2.0 * (rw * rx + ry * rz)))
        let pitchRad = asin(sinPitch)
        let yawRad = atan2(2.0 * (rw * ry - rx * rz), 1.0 - 2.0 * (rx * rx + ry * ry))

        // Ultra-wide 0.5x portrait horizontal FOV ~72 deg; scales inversely with zoom
        let baseHFOVRad = (72.0 * .pi / 180.0) * (0.5 / lockBaseDisplayZoom)
        let baseVFOVRad = baseHFOVRad * (4.0 / 3.0)

        // Turning phone right (+yaw) moves world target left (-dx); tilting up (+pitch) moves world target down (+dy)
        let dx = CGFloat(yawRad / baseHFOVRad)
        let dy = CGFloat(pitchRad / baseVFOVRad)
        if abs(dx - lockScreenOffset.width) >= 0.002 || abs(dy - lockScreenOffset.height) >= 0.002 {
            lockScreenOffset = CGSize(width: dx, height: dy)
        }
    }

    public func angularDeltaDegrees() -> Double {
        guard let anchor = anchorQuaternion,
              let current = manager.deviceMotion?.attitude.quaternion else {
            return 0
        }
        let dot = abs(
            anchor.x * current.x +
            anchor.y * current.y +
            anchor.z * current.z +
            anchor.w * current.w
        )
        let clampedDot = min(1.0, max(-1.0, dot))
        return 2.0 * acos(clampedDot) * 180.0 / .pi
    }
}

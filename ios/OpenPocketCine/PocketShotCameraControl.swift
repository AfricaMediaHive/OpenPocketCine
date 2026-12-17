import Foundation
import OpenPocketViewCore

/// Use only with the existing active Live View session (including a borrowed tile).
/// Never creates a second transport or sends raw DJI commands.
@MainActor final class PocketShotCameraControl {
    enum Failure: Error { case unavailable, invalidSlot, captureRejected, emptyShot, invalidShot, moveRejected }
    private let store: PocketShotStore
    init(store: PocketShotStore) { self.store = store }

    private func ready(_ session: CameraSession, cameraID: UUID) -> Bool {
        session.connectedCamera?.id == cameraID && session.datalink != nil && session.hasGimbal && !session.isLocked && session.gimbalControlSceneActive && !session.isFeedWarming && !session.isLiveVideoStale && !session.gimbalMoveRunning
    }

    func capture(session: CameraSession, cameraID: UUID, index: Int, name: String, duration: Double) throws {
        guard (0..<4).contains(index) else { throw Failure.invalidSlot }
        guard ready(session, cameraID: cameraID) else { throw Failure.unavailable }
        // Reuse upstream stillness/freshness validation; clear scratch slot so a failed capture cannot save an old pose.
        let previous = session.gimbalProgram
        defer { session.gimbalProgram = previous }
        session.gimbalProgram = GimbalProgram()
        session.gimbal.setWaypoint(.a)
        guard let point = session.gimbalProgram.a else { throw Failure.captureRejected }
        let pose = PocketShotPose(yaw: point.yawDeg, pitch: point.pitchDeg, zoom: point.zoom, nativePitch: point.nativePitchDeg)
        guard store.update(cameraID: cameraID, index: index, shot: PocketShot(name: name, pose: pose, duration: duration)) else { throw Failure.invalidShot }
    }

    /// Returns the planned leg duration, not confirmation of physical arrival.
    func recall(session: CameraSession, cameraID: UUID, index: Int) throws -> Double {
        guard (0..<4).contains(index) else { throw Failure.invalidSlot }
        guard ready(session, cameraID: cameraID) else { throw Failure.unavailable }
        let shot = store.shots(cameraID: cameraID)[index]
        guard let pose = shot.pose else { throw Failure.emptyShot }
        guard pose.valid, let native = pose.nativePitch, (-180...180).contains(native), shot.duration.isFinite, (0.5...120).contains(shot.duration) else { throw Failure.invalidShot }
        guard let live = session.gimbal.freshWaypoint else { throw Failure.unavailable }
        let target = GimbalWaypoint(yawDeg: pose.yaw, pitchDeg: pose.pitch, zoom: pose.zoom, nativePitchDeg: native)
        guard target == target.clamped(), live == live.clamped() else { throw Failure.invalidShot }
        let previous = session.gimbalProgram
        session.gimbalProgram = GimbalProgram(a: live, b: target, durationAB: shot.duration)
        session.gimbal.setLegDuration(ab: shot.duration)
        guard session.gimbal.canRunProgrammedMove else { session.gimbalProgram = previous; throw Failure.moveRejected }
        session.gimbal.runProgrammedMove()
        guard session.gimbalMoveRunning else { session.gimbalProgram = previous; throw Failure.moveRejected }
        return session.gimbalProgram.durationAB
    }

    func stop(session: CameraSession, cameraID: UUID) {
        guard session.connectedCamera?.id == cameraID else { return }
        session.gimbal.cancelProgrammedMove()
    }
}
import Foundation

/// Persistent shot data only. Camera movement must be validated by the motion engine.
struct PocketShotPose: Codable, Equatable {
    let yaw: Double
    let pitch: Double
    let zoom: Double
    let nativePitch: Double?
    var valid: Bool {
        yaw.isFinite && pitch.isFinite && zoom.isFinite && zoom >= 1 && (nativePitch?.isFinite ?? true)
    }
}
struct PocketShot: Codable, Equatable {
    var name: String
    var pose: PocketShotPose?
    var duration: Double = 5
}
@MainActor final class PocketShotStore {
    private let defaults: UserDefaults
    private let key = "pocketCommand.shots.v1"
    private var cameras: [String: [PocketShot]]
    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        cameras = defaults.data(forKey: key).flatMap { try? JSONDecoder().decode([String: [PocketShot]].self, from: $0) } ?? [:]
    }
    func shots(cameraID: UUID) -> [PocketShot] {
        if let saved = cameras[cameraID.uuidString], saved.count == 4 { return saved }
        return (1...4).map { PocketShot(name: "Shot \($0)") }
    }
    @discardableResult func update(cameraID: UUID, index: Int, shot: PocketShot) -> Bool {
        guard (0..<4).contains(index), shot.duration.isFinite, (0.5...120).contains(shot.duration), shot.pose?.valid ?? true else { return false }
        var value = shot
        value.name = shot.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.name.isEmpty, value.name.count <= 60 else { return false }
        var list = shots(cameraID: cameraID)
        list[index] = value
        var next = cameras
        next[cameraID.uuidString] = list
        guard let data = try? JSONEncoder().encode(next) else { return false }
        defaults.set(data, forKey: key)
        cameras = next
        return true
    }
}
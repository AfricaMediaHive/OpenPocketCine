import SwiftUI
import OpenPocketViewCore

extension MultiviewSession {
    func stopDashboardMotion() { for tile in tiles { tile.retireDashboardMotion() } }
    func startDashboardMotion(slot: Int) {
        stopDashboardMotion()
        guard tiles.indices.contains(slot), focusedIndex == slot, !closing else { return }
        let tile = tiles[slot]
        guard tiles.allSatisfy({ $0.liveModel == nil && $0.controlsModel == nil }),
              let camera = tile.camera, let driver = tile.driver, tile.controlHost != nil,
              tile.previewFresh, !tile.recovering, !tile.connecting else { return }
        let motion = CameraSession(borrowing: tile.decoder, dashboardMotion: true)
        motion.updateMultiview(camera: camera, driver: driver, status: tile.latestSettings)
        motion.adoptMultiviewPose(tile.pose)
        tile.dashboardMotion = motion
    }
}

struct PocketMotionPad: View {
    let session: CameraSession
    @State private var offset = CGSize.zero
    var body: some View {
        VStack {
            ZStack {
                Circle().fill(.secondary.opacity(0.15)).frame(width: 100, height: 100)
                Circle().fill(.cyan).frame(width: 30, height: 30).offset(offset)
            }.gesture(DragGesture(minimumDistance: 0).onChanged { value in
                let x = Double(value.translation.width), y = Double(value.translation.height)
                let scale = max(40, hypot(x, y))
                offset = CGSize(width: x / scale * 40, height: y / scale * 40)
                session.gimbal.updateStick(x: x / scale, y: y / scale)
            }.onEnded { _ in
                offset = .zero
                session.gimbal.endStick()
            })
            HStack {
                Button("Zoom −") { if let z = session.status.zoomFactor { session.setZoomSlider(max(1, z - 0.1)) } }
                Button("Zoom +") { if let z = session.status.zoomFactor { session.setZoomSlider(z + 0.1) } }
            }.disabled(session.gimbalMoveRunning || session.isLiveVideoStale || session.isFeedWarming || session.datalink == nil)
        }.onDisappear { session.gimbal.endStick(cancelMove: true) }
    }
}
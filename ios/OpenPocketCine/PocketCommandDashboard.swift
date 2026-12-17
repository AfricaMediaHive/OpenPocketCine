import SwiftUI
import OpenPocketViewCore
import OpenCineAppKit

/// Uses the upstream selected tile and never opens a second camera transport.
struct PocketCommandDashboard: View {
    let stage: MultiviewSession
    let store: PocketShotStore
    @Environment(\.scenePhase) private var scenePhase
    @State private var settingsSlot: Int?
    @State private var category: MultiviewSettingsCategory = .iso
    private func closeSettings() {
        if settingsSlot != nil { stage.closeCameraSettings(); settingsSlot = nil }
    }
    private var networkHealth: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(stage.usePhoneHotspot ? "Personal Hotspot (experimental)" : "Shared Wi-Fi")
                .font(.caption.bold())
            Text("\(stage.tiles.filter { $0.previewFresh && $0.camera != nil }.count)/4 live previews")
                .font(.caption)
            ForEach(stage.tiles.indices, id: \.self) { i in
                let tile = stage.tiles[i]
                HStack {
                    Text("CAM \(i + 1)")
                    Spacer()
                    Text(tile.camera == nil ? "Empty" : tile.previewFresh ? "Live" : tile.connecting ? "Connecting" : "No fresh preview")
                        .foregroundStyle(tile.previewFresh && tile.camera != nil ? Color.green : Color.secondary)
                }.font(.caption)
            }
            if let error = stage.networkSetupError { Text(error).font(.caption).foregroundStyle(.orange) }
        }.padding(6)
    }

    var body: some View {
        let slot = stage.focusedIndex
        ScrollView { VStack(alignment: .leading, spacing: 8) {
            Text("POCKET COMMAND 8").font(.headline)
            networkHealth
            Picker("Camera", selection: Binding(get: { stage.focusedIndex }, set: { stage.focusedIndex = $0 })) {
                ForEach(stage.tiles.indices, id: \.self) { i in Text("CAM \(i + 1)").tag(i) }
            }.pickerStyle(.segmented)
            if stage.tiles.indices.contains(slot), let camera = stage.tiles[slot].camera {
                if settingsSlot == slot {
                    Button("Back to motion") { closeSettings() }
                    if let state = stage.cameraSettings(slot: slot) {
                        Picker("Setting", selection: $category) {
                            ForEach(state.categories, id: \.self) { item in Text(item.title).tag(item) }
                        }
                        if state.categories.contains(category) {
                            stage.settingsControls(slot: slot, category: category,
                                enabled: stage.controlsAvailable(for: stage.tiles[slot]) && !category.locked(recording: state.recording),
                                presented: { settingsSlot == slot && stage.focusedIndex == slot },
                                close: { closeSettings() })
                        }
                        if let note = state.note { Text(note).font(.caption) }
                    } else { Text("Settings unavailable").font(.caption) }
                } else if let motion = stage.tiles[slot].dashboardMotion {
                    PocketMotionPad(session: motion)
                    PocketShotPanel(store: store, cameraID: camera.id, session: motion).id(camera.id)
                    Button("Release motion control") { stage.stopDashboardMotion() }
                } else {
                    Button("Enable motion control") { stage.startDashboardMotion(slot: slot) }
                    PocketShotPanel(store: store, cameraID: camera.id, session: nil).id(camera.id)
                }
                if settingsSlot != slot {
                    Button("Camera settings") {
                        closeSettings()
                        stage.stopDashboardMotion()
                        category = .iso
                        if stage.openCameraSettings(stage.tiles[slot]) != nil { settingsSlot = slot }
                    }.disabled(!stage.controlsAvailable(for: stage.tiles[slot]))
                }
            } else {
                Text("Connect a camera using the existing multiview controls.").font(.caption)
            }
        }.padding(10) }
        .onChange(of: slot) { _, _ in closeSettings(); stage.stopDashboardMotion() }
        .onChange(of: scenePhase) { _, phase in if phase != .active { closeSettings(); stage.stopDashboardMotion() } }
        .onDisappear { closeSettings(); stage.stopDashboardMotion() }
    }
}

struct PocketShotPanel: View {
    let store: PocketShotStore
    let cameraID: UUID
    let session: CameraSession?
    @State private var revision = 0
    @State private var note = ""
    var body: some View {
        let _ = revision
        VStack(alignment: .leading, spacing: 6) {
            Text("CUSTOM SHOTS").font(.caption.bold())
            ForEach(0..<4, id: \.self) { index in
                let shot = store.shots(cameraID: cameraID)[index]
                VStack(alignment: .leading, spacing: 3) {
                    HStack {
                        Text("P\(index + 1)").font(.caption.bold())
                        TextField("Shot name", text: Binding(get: { store.shots(cameraID: cameraID)[index].name }, set: { name in
                            var value = store.shots(cameraID: cameraID)[index]; value.name = name
                            if store.update(cameraID: cameraID, index: index, shot: value) { revision += 1 }
                        })).textFieldStyle(.roundedBorder)
                    }
                    Stepper("\(shot.duration, specifier: "%.1f") s", value: Binding(get: { store.shots(cameraID: cameraID)[index].duration }, set: { duration in
                        var value = store.shots(cameraID: cameraID)[index]; value.duration = duration
                        if store.update(cameraID: cameraID, index: index, shot: value) { revision += 1 }
                    }), in: 0.5...120, step: 0.5).font(.caption)
                    HStack {
                        Button("Save pose") {
                            guard let session else { return }
                            do { try PocketShotCameraControl(store: store).capture(session: session, cameraID: cameraID, index: index, name: shot.name, duration: shot.duration); revision += 1; note = "Pose saved" }
                            catch { note = "Capture rejected: \(error)" }
                        }.disabled(session == nil)
                        Button("Recall") {
                            guard let session else { return }
                            do { _ = try PocketShotCameraControl(store: store).recall(session: session, cameraID: cameraID, index: index); note = "Move requested" }
                            catch { note = "Recall rejected: \(error)" }
                        }.disabled(session == nil || shot.pose == nil)
                    }.buttonStyle(.bordered).font(.caption)
                }
            }
            if let session {
                Button("Stop movement", role: .destructive) { PocketShotCameraControl(store: store).stop(session: session, cameraID: cameraID) }
            }
            Text(note).font(.caption)
        }
    }
}
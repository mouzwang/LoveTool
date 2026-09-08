import SwiftData
import SwiftUI

struct LanSyncSettingsView: View {
    @Environment(SyncEngine.self) private var engine
    @State private var pinInput = ""
    @State private var selectedPeer: BonjourPeer?
    @State private var errorMessage: String?
    @State private var conflicts: [SyncConflict] = []
    @State private var peers: [SyncPeer] = []

    var body: some View {
        List {
            Section("本机") {
                LabeledContent("设备", value: LocalDeviceIdentity.name)
                LabeledContent("状态", value: engine.statusText)
                if let pin = engine.pendingPIN {
                    LabeledContent("配对码", value: pin)
                        .font(.title2.monospaced())
                }
                Text("配对一次后会记住对方。之后只要两台都打开 App 并在同一 Wi‑Fi，就会在后台自动同步，不会卡住界面。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            Section("首次配对") {
                Button("显示配对码（让对方连我）") { engine.beginPairing() }
                Button("查找附近设备") { engine.startBrowsing() }
                ForEach(engine.discoveredPeers) { peer in
                    Button(peer.name) { selectedPeer = peer }
                }
            }

            if let selectedPeer {
                Section("连接到 \(selectedPeer.name)") {
                    TextField("输入对方配对码", text: $pinInput)
                        .keyboardType(.numberPad)
                    Button("配对并同步") {
                        engine.connect(to: selectedPeer, pin: pinInput)
                    }
                }
            }

            Section("已配对") {
                if peers.isEmpty {
                    Text("还没有配对设备").foregroundStyle(.secondary)
                } else {
                    ForEach(peers, id: \.deviceID) { peer in
                        LabeledContent(peer.deviceName, value: "之后会自动同步")
                    }
                }
            }

            Section("冲突") {
                if conflicts.isEmpty {
                    Text("没有待处理冲突").foregroundStyle(.secondary)
                } else {
                    ForEach(conflicts, id: \.id) { conflict in
                        VStack(alignment: .leading, spacing: 8) {
                            Text("同一笔记账被两边同时修改")
                            HStack {
                                Button("保留本机") { Task { await resolve(conflict, takeRemote: false) } }
                                Button("采用对方") { Task { await resolve(conflict, takeRemote: true) } }
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle("局域网同步")
        .onAppear { refresh() }
        .onChange(of: engine.statusText) { _, _ in refresh() }
        .alert("同步失败", isPresented: Binding(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } }
        )) {
            Button("好", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
    }

    private func refresh() {
        do {
            peers = try engine.pairedPeers()
            conflicts = try engine.pendingConflicts()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func resolve(_ conflict: SyncConflict, takeRemote: Bool) async {
        do {
            try await engine.resolve(conflict, takeRemote: takeRemote)
            refresh()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

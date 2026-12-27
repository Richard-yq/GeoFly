import SwiftUI
import UniformTypeIdentifiers

struct PlacesSheet: View {
    let model: FlyModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section("收藏") {
                    if model.favorites.isEmpty {
                        Text("選好地點後按星號，就會存在這裡").font(.subheadline).foregroundStyle(.secondary)
                    }
                    ForEach(model.favorites) { row($0) }
                }
                if !model.recents.isEmpty {
                    Section {
                        ForEach(model.recents) { row($0) }
                    } header: {
                        HStack {
                            Text("最近")
                            Spacer()
                            Button("清除") { model.clearRecents() }.font(.footnote)
                        }
                    }
                }
            }
            .navigationTitle("地點").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
    }

    private func row(_ place: Place) -> some View {
        HStack {
            Button { model.choose(place); dismiss() } label: { PlaceLabel(place: place) }.buttonStyle(.plain)
            StarButton(model: model, place: place)
        }
    }
}

struct SetupSheet: View {
    let model: FlyModel
    let engine: Engine
    @State private var picking = false
    @State private var badFile = false

    var body: some View {
        NavigationStack {
            List {
                step(1, "和 Mac 配對", done: engine.hasPairing,
                     text: engine.hasPairing ? "這支 iPhone 已完成配對。" : "用傳輸線接上 Mac，由 GeoFly 放入配對檔。") {
                    if !engine.hasPairing { Button("改用檔案匯入") { picking = true } }
                }
                step(2, "開啟通道", done: engine.linked,
                     text: engine.linked ? "通道已接通。"
                        : "安裝 WireGuard 後，把通道加進去，再打開 GeoFly 的開關。通道只在手機內運作，不影響上網。") {
                    if !engine.linked {
                        if let config = engine.configFile {
                            ShareLink(item: config) { Text("將通道加入 WireGuard") }
                        }
                        Link("下載 WireGuard", destination: URL(string: "https://apps.apple.com/app/id1441195209")!)
                    }
                }
                step(3, "允許使用位置", done: engine.background.isAllowed,
                     text: engine.background.isAllowed ? "鎖定畫面或切換 App 時會繼續模擬。"
                        : "沒有這個權限，離開 GeoFly 後位置就會恢復。") {
                    if engine.background.authorization == .notDetermined {
                        Button("允許") { engine.background.ask() }
                    } else if !engine.background.isAllowed {
                        Link("打開設定", destination: URL(string: UIApplication.openSettingsURLString)!)
                    }
                }
                if !engine.detail.isEmpty {
                    Section("上次的問題") {
                        Text(engine.detail).font(.footnote.monospaced()).foregroundStyle(.secondary).textSelection(.enabled)
                    }
                }
            }
            .navigationTitle("連線設定").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成") { model.finishSetup() } } }
        }
        .fileImporter(isPresented: $picking, allowedContentTypes: [.data]) { result in
            if case .success(let url) = result { badFile = !engine.importPairing(url) }
        }
        .alert("這不是 GeoFly 的配對檔", isPresented: $badFile) {}
    }

    private func step(_ number: Int, _ title: String, done: Bool, text: String,
                      @ViewBuilder actions: () -> some View) -> some View {
        Section {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: done ? "checkmark.circle.fill" : "\(number).circle")
                    .font(.title2).foregroundStyle(done ? .green : Color.fly)
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.headline)
                    Text(text).font(.subheadline).foregroundStyle(.secondary)
                }
            }
            .accessibilityElement(children: .combine)
            actions()
        }
    }
}

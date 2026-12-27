import GeoFlyCore
import MapKit
import SwiftUI

struct ContentView: View {
    @Bindable var model: AppModel

    var body: some View {
        ZStack {
            MapCanvas(model: model).ignoresSafeArea()

            VStack(spacing: 0) {
                HStack(alignment: .top, spacing: 12) {
                    SearchBar(model: model)
                    Spacer(minLength: 0)
                    DevicePill(model: model)
                }
                Spacer(minLength: 0)
            }
            .padding(16)

            VStack(spacing: 10) {
                Spacer(minLength: 0)
                if let toast = model.toast {
                    Text(toast)
                        .font(.system(size: 13, weight: .medium))
                        .lineLimit(1)
                        .padding(.horizontal, 16).padding(.vertical, 9)
                        .glass(Capsule())
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
                ModeCard(model: model)
                TabBar(mode: $model.mode)
            }
            .padding(.bottom, 18)

            HStack {
                Spacer()
                VStack {
                    Spacer()
                    MapButtons(model: model)
                }
            }
            .padding(18)
        }
    }
}

// MARK: Map

struct MapCanvas: View {
    @Bindable var model: AppModel

    var body: some View {
        MapReader { proxy in
            Map(position: $model.camera) {
                if model.mode == .route {
                    if model.routePath.count > 1 {
                        MapPolyline(coordinates: model.routePath.map(\.cl))
                            .stroke(Color.fly, style: .init(lineWidth: 6, lineCap: .round, lineJoin: .round))
                    }
                    ForEach(Array(model.waypoints.enumerated()), id: \.offset) { i, point in
                        Annotation("", coordinate: point.cl) { WaypointDot(number: i + 1) }
                    }
                } else if let pin = model.pin {
                    Marker(pin.title, coordinate: pin.coordinate.cl).tint(.red)
                }
                if let applied = model.applied {
                    Annotation("", coordinate: applied.cl) { LocationDot() }
                }
            }
            .mapStyle(model.satellite ? .hybrid(elevation: .realistic) : .standard(elevation: .realistic))
            .mapControls {}
            .onMapCameraChange(frequency: .continuous) { context in
                model.lastCamera = context.camera
                model.visibleRegion = context.region
            }
            .onChange(of: model.camera.positionedByUser) { _, byUser in
                if byUser { model.following = false }
            }
            .onTapGesture { point in
                NSApp.keyWindow?.makeFirstResponder(nil)
                if let c = proxy.convert(point, from: .local) { model.mapClicked(Coordinate(c)) }
            }
        }
    }
}

struct LocationDot: View {
    @State private var pulse = false

    var body: some View {
        ZStack {
            Circle().fill(Color.fly.opacity(0.25))
                .frame(width: 46, height: 46)
                .scaleEffect(pulse ? 1 : 0.5).opacity(pulse ? 0 : 1)
            Circle().fill(.white).frame(width: 22, height: 22).shadow(color: .black.opacity(0.3), radius: 4, y: 1)
            Circle().fill(Color.fly).frame(width: 15, height: 15)
        }
        .onAppear { withAnimation(.easeOut(duration: 1.8).repeatForever(autoreverses: false)) { pulse = true } }
        .allowsHitTesting(false)
    }
}

struct WaypointDot: View {
    let number: Int
    var body: some View {
        Text("\(number)")
            .font(.system(size: 12, weight: .bold, design: .rounded))
            .foregroundStyle(.white)
            .frame(width: 24, height: 24)
            .background(Color.fly, in: Circle())
            .overlay(Circle().strokeBorder(.white, lineWidth: 2))
            .shadow(color: .black.opacity(0.25), radius: 3, y: 1)
    }
}

struct MapButtons: View {
    @Bindable var model: AppModel
    @State private var showPlaces = false

    var body: some View {
        VStack(spacing: 0) {
            button("star", "收藏與最近", active: showPlaces) { showPlaces.toggle() }
                .popover(isPresented: $showPlaces, arrowEdge: .leading) {
                    PlacesList(model: model) { showPlaces = false }
                }
            button(model.satellite ? "map" : "globe.asia.australia", "切換地圖樣式") { model.satellite.toggle() }
            button(model.following ? "location.fill" : "location", "跟隨模擬位置", active: model.following) {
                model.setFollowing(!model.following)
            }
            .disabled(model.applied == nil)
        }
        .padding(4)
        .glass(Capsule())
    }

    private func button(_ icon: String, _ help: String, active: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(active ? Color.fly : .primary)
                .frame(width: 40, height: 40)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
        .accessibilityLabel(help)
    }
}

struct PlacesList: View {
    @Bindable var model: AppModel
    let dismiss: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 4) {
                header("收藏")
                if model.favorites.isEmpty {
                    Text("選好地點後按星號，就會存在這裡").font(.callout).foregroundStyle(.secondary).padding(8)
                }
                ForEach(model.favorites) { row($0) }
                if !model.recents.isEmpty {
                    HStack {
                        header("最近")
                        Spacer()
                        Button("清除") { model.clearRecents() }.buttonStyle(.plain)
                            .font(.caption).foregroundStyle(.secondary).padding(.trailing, 8)
                    }
                    ForEach(model.recents) { row($0) }
                }
            }
            .padding(12)
        }
        .frame(width: 300, height: 340)
    }

    private func header(_ text: String) -> some View {
        Text(text).font(.headline).padding(.horizontal, 8).padding(.top, 6)
    }

    private func row(_ place: Place) -> some View {
        HStack {
            Button { model.choose(place); dismiss() } label: { PlaceLabel(place: place) }.buttonStyle(.plain)
            StarButton(model: model, place: place)
        }
        .padding(8)
    }
}

struct PlaceLabel: View {
    let place: Place
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(place.title).font(.system(size: 13, weight: .medium)).lineLimit(1)
            Text(place.subtitle.isEmpty ? place.coordinate.text : place.subtitle)
                .font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }
}

struct StarButton: View {
    let model: AppModel
    let place: Place
    var body: some View {
        let on = model.isFavorite(place.coordinate)
        Button { model.toggleFavorite(place) } label: {
            Image(systemName: on ? "star.fill" : "star").foregroundStyle(on ? .yellow : .secondary)
                .frame(width: 26, height: 26).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(on ? "移除收藏" : "加入收藏")
    }
}

// MARK: Top bar

struct SearchBar: View {
    @Bindable var model: AppModel
    @State private var text = ""
    @State private var results: [Place] = []
    @State private var noResults = false
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("搜尋地點或輸入座標", text: $text)
                    .textFieldStyle(.plain)
                    .focused($focused)
                    .onSubmit { Task { if let first = await model.search(text).first { pick(first) } else { noResults = true } } }
                if !text.isEmpty {
                    Button { text = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
                        .buttonStyle(.plain).accessibilityLabel("清除搜尋")
                }
            }
            .font(.system(size: 14))
            .padding(.horizontal, 14).frame(height: 42)
            .glass(Capsule())

            if focused, !results.isEmpty || noResults {
                VStack(spacing: 0) {
                    if results.isEmpty {
                        Text("找不到符合的地點").font(.system(size: 13)).foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading).padding(10)
                    }
                    ForEach(results) { place in
                        Button { pick(place) } label: { PlaceLabel(place: place).padding(.horizontal, 10).padding(.vertical, 7) }
                            .buttonStyle(.plain)
                    }
                }
                .padding(6)
                .glass(RoundedRectangle(cornerRadius: 22, style: .continuous))
            }
        }
        .frame(maxWidth: 320)
        .task(id: text) {
            noResults = false
            let query = text.trimmingCharacters(in: .whitespaces)
            guard !query.isEmpty else { results = []; return }
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { return }
            let found = await model.search(query)
            guard !Task.isCancelled else { return }
            results = found
            noResults = found.isEmpty
        }
    }

    private func pick(_ place: Place) {
        text = ""
        results = []
        focused = false
        model.choose(place)
    }
}

struct PhoneRow: View {
    let model: AppModel
    let phone: Phone
    let onPick: () -> Void

    var body: some View {
        let selected = phone.id == model.selectedPhone
        HStack(spacing: 8) {
            Button { model.use(phone); onPick() } label: {
                HStack(spacing: 10) {
                    Image(systemName: "iphone").font(.system(size: 17)).frame(width: 20)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(model.label(phone)).font(.system(size: 13, weight: .medium)).lineLimit(1)
                        Text(detail(selected)).font(.system(size: 11)).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                    if selected { Image(systemName: "checkmark").fontWeight(.semibold).foregroundStyle(Color.fly) }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(selected ? .isSelected : [])
            if !phone.onUSB {
                Button { model.forget(phone) } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.tertiary)
                        .frame(width: 22, height: 22).contentShape(Rectangle())
                }
                .buttonStyle(.plain).help("從清單移除").accessibilityLabel("從清單移除\(phone.name)")
            }
        }
        .padding(.horizontal, 10).padding(.vertical, 8)
        .background(.primary.opacity(selected ? 0.07 : 0), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func detail(_ selected: Bool) -> String {
        if selected, model.isReady { return model.device.isWireless ? "已用 Wi‑Fi 連線" : "已用傳輸線連線" }
        return phone.onUSB ? "已接上傳輸線" : selected ? "等待連線" : "曾經連過"
    }
}

struct ConnectionPanel: View {
    @Bindable var model: AppModel
    let install: (Phone) -> Void
    let dismiss: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if !model.phones.isEmpty {
                Text("選擇 iPhone").font(.system(size: 14, weight: .semibold))
                VStack(spacing: 2) {
                    ForEach(model.phones) { PhoneRow(model: model, phone: $0, onPick: dismiss) }
                }
                .padding(.horizontal, -6)
                Divider()
            }
            Toggle(isOn: $model.wifiEnabled) {
                Label("Wi‑Fi 無線連線", systemImage: "wifi").font(.system(size: 14, weight: .semibold))
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .toggleStyle(.switch)
            Text("每台 iPhone 第一次請先接傳輸線，之後在同一個 Wi‑Fi 就能無線連線。")
                .font(.system(size: 12)).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if model.device.state == .network {
                Button("打開「區域網路」設定") {
                    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_LocalNetwork")!)
                }
                .buttonStyle(PrimaryButton())
            }
            InstallSection(model: model, open: install)
        }
        .padding(16)
        .frame(width: 290)
    }
}

struct DevicePill: View {
    @Bindable var model: AppModel
    @State private var showConnection = false
    @State private var installing: Phone?

    var body: some View {
        VStack(alignment: .trailing, spacing: 8) {
            Button { showConnection.toggle() } label: { HStack(spacing: 10) {
                Image(systemName: model.device.state == .none ? "iphone.slash" : "iphone").font(.system(size: 17))
                VStack(alignment: .leading, spacing: 1) {
                    Text(model.device.name ?? "iPhone").font(.system(size: 13, weight: .semibold)).lineLimit(1)
                    Text(detail).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(2)
                }
                if [.starting, .connecting, .preparing].contains(model.device.state) {
                    ProgressView().controlSize(.small)
                } else {
                    Circle().fill(color).frame(width: 8, height: 8)
                }
            }
            .padding(.horizontal, 14).frame(minHeight: 42)
            .contentShape(Capsule()) }
            .buttonStyle(.plain)
            .glass(Capsule())
            .help("連線設定")
            .popover(isPresented: $showConnection, arrowEdge: .bottom) {
                ConnectionPanel(model: model, install: { showConnection = false; installing = $0 }) { showConnection = false }
            }
            .sheet(item: $installing) { InstallSheet(installer: model.installer, phone: $0) }

            if model.applied != nil {
                Button { model.restoreRealLocation() } label: {
                    Label("恢復真實位置", systemImage: "arrow.uturn.backward")
                        .font(.system(size: 13, weight: .semibold)).foregroundStyle(.red)
                        .padding(.horizontal, 14).frame(height: 36).contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .glass(Capsule())
                .transition(.scale(scale: 0.8, anchor: .topTrailing).combined(with: .opacity))
            }
        }
        .frame(maxWidth: 300, alignment: .trailing)
        .animation(.smooth, value: model.applied != nil)
    }

    private var detail: String {
        guard model.isReady else { return model.device.message }
        return (model.device.isWireless ? "Wi‑Fi" : "USB") + "・iOS \(model.device.ios ?? "")・" + (model.applied == nil ? "真實位置" : "模擬中")
    }

    private var color: Color {
        switch model.device.state {
        case .ready: .green
        case .none: .gray
        case .error, .unsupported: .red
        default: .orange
        }
    }
}

struct TabBar: View {
    @Binding var mode: Mode
    @Namespace private var space

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Mode.allCases) { item in
                Button { withAnimation(.snappy(duration: 0.3)) { mode = item } } label: {
                    VStack(spacing: 3) {
                        Image(systemName: item.icon).font(.system(size: 17, weight: .medium)).frame(height: 20)
                        Text(item.rawValue).font(.system(size: 10.5, weight: .semibold))
                    }
                    .foregroundStyle(mode == item ? Color.fly : .primary)
                    .frame(width: 88, height: 48)
                    .background {
                        if mode == item {
                            Capsule().fill(.primary.opacity(0.09)).matchedGeometryEffect(id: "tab", in: space)
                        }
                    }
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(mode == item ? .isSelected : [])
            }
        }
        .padding(5)
        .glass(Capsule())
    }
}

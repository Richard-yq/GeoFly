import MapKit
import SwiftUI

struct MapScreen: View {
    @Bindable var model: FlyModel
    @FocusState private var searching: Bool

    var body: some View {
        ZStack {
            MapCanvas(model: model) { searching = false }.ignoresSafeArea()

            VStack(alignment: .leading, spacing: 10) {
                SearchBar(model: model, focused: $searching)
                if !searching { StatusRow(model: model) }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 16).padding(.top, 6)

            if !searching {
                VStack(spacing: 10) {
                    Spacer(minLength: 0)
                    HStack { Spacer(); MapButtons(model: model) }
                    if let toast = model.toast {
                        Text(toast).font(.subheadline.weight(.medium)).lineLimit(2)
                            .padding(.horizontal, 16).padding(.vertical, 10)
                            .glass(Capsule())
                            .transition(.move(edge: .bottom).combined(with: .opacity))
                    }
                    ModeCard(model: model)
                    TabBar(mode: $model.mode)
                }
                .padding(.horizontal, 16).padding(.bottom, 4)
                .transition(.opacity)
            }
        }
        .animation(.smooth(duration: 0.25), value: searching)
        .sensoryFeedback(.success, trigger: model.engine.phase == .holding) { _, holding in holding }
    }
}

struct MapCanvas: View {
    @Bindable var model: FlyModel
    let onTap: () -> Void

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
                if byUser { model.setFollowing(false) }
            }
            .onTapGesture { point in
                onTap()
                if let c = proxy.convert(point, from: .local) { model.mapTapped(Coordinate(c)) }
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
            .font(.system(size: 13, weight: .bold, design: .rounded))
            .foregroundStyle(.white)
            .frame(width: 26, height: 26)
            .background(Color.fly, in: Circle())
            .overlay(Circle().strokeBorder(.white, lineWidth: 2))
            .shadow(color: .black.opacity(0.25), radius: 3, y: 1)
            .allowsHitTesting(false)
    }
}

// MARK: Status

struct StatusRow: View {
    let model: FlyModel

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Button { model.showSetup = true } label: {
                HStack(spacing: 8) {
                    if busy { ProgressView().controlSize(.small) } else { Circle().fill(color).frame(width: 9, height: 9) }
                    Text(text).font(.subheadline.weight(.medium)).multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, 14).padding(.vertical, 9)
            }
            .buttonStyle(.plain)
            .glass(RoundedRectangle(cornerRadius: 20, style: .continuous))
            .accessibilityHint("打開連線設定")
            Spacer(minLength: 0)
            if model.isSimulating, model.engine.phase != .restoring {
                Button { model.restoreRealLocation() } label: {
                    Label("恢復", systemImage: "arrow.uturn.backward")
                        .font(.subheadline.weight(.semibold)).foregroundStyle(.red)
                        .padding(.horizontal, 14).padding(.vertical, 9)
                }
                .buttonStyle(.plain)
                .glass(Capsule())
                .accessibilityLabel("恢復真實位置")
            }
        }
        .animation(.smooth, value: model.engine.phase)
    }

    private var busy: Bool {
        switch model.engine.phase {
        case .connecting, .reconnecting, .restoring: true
        default: false
        }
    }

    private var text: String {
        switch model.engine.phase {
        case .idle: !model.engine.hasPairing ? "尚未完成設定" : model.engine.linked ? "真實位置" : "通道未開啟"
        case .connecting(let step): step
        case .holding: "模擬中"
        case .reconnecting: "連線中斷，正在重新連線"
        case .restoring: "正在恢復"
        case .failed(let reason): reason
        }
    }

    private var color: Color {
        switch model.engine.phase {
        case .holding: .green
        case .failed: .red
        default: model.engine.hasPairing && model.engine.linked ? .gray : .orange
        }
    }
}

struct MapButtons: View {
    @Bindable var model: FlyModel
    @State private var showPlaces = false

    var body: some View {
        VStack(spacing: 0) {
            button("star", "收藏與最近") { showPlaces = true }
            button(model.satellite ? "map" : "globe.asia.australia", "切換地圖樣式") { model.satellite.toggle() }
            button(model.following ? "location.fill" : "location", "跟隨模擬位置", active: model.following) {
                model.setFollowing(!model.following)
            }
            .disabled(model.applied == nil).opacity(model.applied == nil ? 0.35 : 1)
        }
        .padding(3)
        .glass(Capsule())
        .sheet(isPresented: $showPlaces) { PlacesSheet(model: model) }
    }

    private func button(_ icon: String, _ label: String, active: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(active ? Color.fly : .primary)
                .frame(width: 44, height: 46)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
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
                        Image(systemName: item.icon).font(.system(size: 19, weight: .medium)).frame(height: 22)
                        Text(item.rawValue).font(.system(size: 11, weight: .semibold))
                    }
                    .foregroundStyle(mode == item ? Color.fly : .primary)
                    .frame(maxWidth: 96, minHeight: 52)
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

// MARK: Search

struct SearchBar: View {
    @Bindable var model: FlyModel
    var focused: FocusState<Bool>.Binding
    @State private var text = ""
    @State private var results: [Place] = []
    @State private var noResults = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("搜尋地點或輸入座標", text: $text)
                    .focused(focused)
                    .submitLabel(.search)
                    .autocorrectionDisabled()
                    .onSubmit { Task { if let first = await model.search(text).first { pick(first) } else { noResults = true } } }
                if focused.wrappedValue || !text.isEmpty {
                    Button { text = ""; focused.wrappedValue = false } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                            .frame(width: 36, height: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).accessibilityLabel("取消搜尋")
                }
            }
            .padding(.leading, 16).padding(.trailing, 8).frame(height: 48)
            .glass(Capsule())

            if focused.wrappedValue, !results.isEmpty || noResults {
                VStack(spacing: 0) {
                    if results.isEmpty {
                        Text("找不到符合的地點").foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading).padding(12)
                    }
                    ForEach(results) { place in
                        Button { pick(place) } label: { PlaceLabel(place: place).padding(.horizontal, 12).padding(.vertical, 9) }
                            .buttonStyle(.plain)
                    }
                }
                .padding(6)
                .glass(RoundedRectangle(cornerRadius: 24, style: .continuous))
            }
        }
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
        focused.wrappedValue = false
        model.choose(place)
    }
}

struct PlaceLabel: View {
    let place: Place
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(place.title).font(.body.weight(.medium)).lineLimit(1)
            Text(place.subtitle.isEmpty ? place.coordinate.text : place.subtitle)
                .font(.footnote).foregroundStyle(.secondary).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }
}

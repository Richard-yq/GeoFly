import SwiftUI

struct ModeCard: View {
    @Bindable var model: FlyModel

    var body: some View {
        Group {
            switch model.mode {
            case .teleport: TeleportCard(model: model)
            case .route: RouteCard(model: model)
            case .joystick: JoystickCard(model: model)
            }
        }
        .padding(16)
        .frame(maxWidth: 430)
        .glass(RoundedRectangle(cornerRadius: 30, style: .continuous))
    }
}

struct Hint: View {
    let icon: String, text: String
    var body: some View {
        Label(text, systemImage: icon)
            .font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, minHeight: 32)
    }
}

struct StarButton: View {
    let model: FlyModel
    let place: Place
    var body: some View {
        let on = model.isFavorite(place.coordinate)
        Button { model.toggleFavorite(place) } label: {
            Image(systemName: on ? "star.fill" : "star").font(.title3).foregroundStyle(on ? .yellow : .secondary)
                .frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(on ? "移除收藏" : "加入收藏")
    }
}

struct TeleportCard: View {
    let model: FlyModel

    var body: some View {
        if let pin = model.pin {
            VStack(spacing: 14) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(pin.title).font(.headline).lineLimit(1)
                        if !pin.subtitle.isEmpty {
                            Text(pin.subtitle).font(.footnote).foregroundStyle(.secondary).lineLimit(1)
                        }
                        Text(pin.coordinate.text).font(.footnote.monospacedDigit())
                            .foregroundStyle(.secondary).textSelection(.enabled)
                    }
                    Spacer()
                    StarButton(model: model, place: pin)
                }
                Button { model.teleport() } label: { Label("傳送到這裡", systemImage: "location.fill") }
                    .buttonStyle(PrimaryButton())
            }
        } else {
            Hint(icon: "hand.tap", text: "點一下地圖，選擇要去的地方")
        }
    }
}

struct RouteCard: View {
    @Bindable var model: FlyModel

    var body: some View {
        VStack(spacing: 14) {
            if let walker = model.walker {
                VStack(spacing: 8) {
                    ProgressView(value: walker.progress).tint(Color.fly)
                    HStack {
                        Text(distance(walker.offset))
                        Spacer()
                        Text(distance(walker.length))
                    }
                    .font(.footnote.monospacedDigit()).foregroundStyle(.secondary)
                }
            } else if model.routePath.count > 1 {
                HStack {
                    summary
                    Spacer()
                    editButtons
                }
                HStack {
                    Picker("移動方式", selection: $model.loopMode) {
                        Text("單程").tag(LoopMode.once)
                        Text("來回").tag(LoopMode.backAndForth)
                        Text("循環").tag(LoopMode.loop)
                    }
                    .pickerStyle(.segmented).labelsHidden().frame(maxWidth: 180)
                    Spacer()
                    Toggle("沿道路", isOn: $model.followRoads).font(.subheadline).fixedSize()
                }
            } else if model.waypoints.isEmpty {
                Hint(icon: "hand.tap", text: "依序點地圖，加入路線上的點")
            } else {
                HStack {
                    Text(model.isRouting ? "正在規劃路線…" : "再點一個位置").font(.subheadline.weight(.medium))
                    Spacer()
                    editButtons
                }
            }
            SpeedControl(model: model)
            HStack(spacing: 10) {
                Button { model.playPause() } label: {
                    Label(model.isPlaying ? "暫停" : model.walker == nil ? "開始移動" : "繼續",
                          systemImage: model.isPlaying ? "pause.fill" : "play.fill")
                }
                .buttonStyle(PrimaryButton())
                .disabled(model.routePath.count < 2 || model.isRouting)
                if model.walker != nil {
                    Button { model.stopRoute() } label: { Image(systemName: "stop.fill") }
                        .buttonStyle(RoundButton()).accessibilityLabel("停止路線")
                }
            }
        }
    }

    private var summary: some View {
        let length = zip(model.routePath, model.routePath.dropFirst()).reduce(0) { $0 + $1.0.distance(to: $1.1) }
        let minutes = Int((length / (model.speed / 3.6) / 60).rounded(.up))
        return VStack(alignment: .leading, spacing: 2) {
            Text(distance(length)).font(.headline)
            Text("約 \(minutes >= 60 ? "\(minutes / 60) 小時 \(minutes % 60) 分" : "\(minutes) 分鐘")・\(model.waypoints.count) 個點")
                .font(.footnote).foregroundStyle(.secondary)
        }
    }

    private var editButtons: some View {
        HStack(spacing: 8) {
            if model.isRouting { ProgressView().controlSize(.small) }
            Button { model.undoWaypoint() } label: { Image(systemName: "arrow.uturn.backward") }.accessibilityLabel("移除上一個點")
            Button { model.clearRoute() } label: { Image(systemName: "trash") }.accessibilityLabel("清除路線")
        }
        .buttonStyle(RoundButton())
    }

    private func distance(_ metres: Double) -> String {
        metres < 1000 ? "\(Int(metres)) 公尺" : String(format: "%.1f 公里", metres / 1000)
    }
}

struct JoystickCard: View {
    let model: FlyModel

    var body: some View {
        if model.isSimulating {
            VStack(spacing: 14) {
                Pad(model: model)
                    .disabled(model.engine.phase != .holding).opacity(model.engine.phase == .holding ? 1 : 0.4)
                SpeedControl(model: model)
            }
        } else if let pin = model.pin {
            VStack(spacing: 14) {
                PlaceLabel(place: pin)
                Button { model.startJoystick() } label: { Label("從這裡開始", systemImage: "dpad.fill") }
                    .buttonStyle(PrimaryButton())
            }
        } else {
            Hint(icon: "hand.tap", text: "點一下地圖，選擇起點")
        }
    }
}

struct Pad: View {
    let model: FlyModel
    private let size: CGFloat = 150, radius: CGFloat = 48

    var body: some View {
        ZStack {
            Circle().fill(.primary.opacity(0.07))
            Circle().strokeBorder(.primary.opacity(0.08))
            Circle().fill(Color.fly.gradient)
                .overlay(Circle().strokeBorder(.white.opacity(0.5)))
                .shadow(color: .black.opacity(0.2), radius: 5, y: 2)
                .frame(width: 54, height: 54)
                .offset(x: model.stick.width * radius, y: model.stick.height * radius)
                .animation(.snappy(duration: 0.15), value: model.stick)
        }
        .frame(width: size, height: size)
        .contentShape(Circle())
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { drag in
                    let x = (drag.location.x - size / 2) / radius, y = (drag.location.y - size / 2) / radius
                    let length = max(1, hypot(x, y))
                    model.stick = CGSize(width: x / length, height: y / length)
                }
                .onEnded { _ in model.stick = .zero }
        )
        .accessibilityLabel("方向搖桿")
    }
}

struct SpeedControl: View {
    @Bindable var model: FlyModel

    var body: some View {
        HStack(spacing: 8) {
            HStack(spacing: 0) {
                ForEach(Pace.allCases) { pace in
                    let on = model.speed == pace.kmh
                    Button { model.speed = pace.kmh } label: {
                        Image(systemName: pace.icon).font(.system(size: 15, weight: .medium))
                            .foregroundStyle(on ? Color.fly : .primary)
                            .frame(width: 38, height: 36)
                            .background(.primary.opacity(on ? 0.09 : 0), in: Capsule())
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).accessibilityLabel(pace.rawValue)
                }
            }
            Slider(value: Binding(get: { model.speed }, set: { model.speed = $0.rounded() }), in: 1...120)
                .accessibilityLabel("速度")
            Text("\(Int(model.speed)) km/h").font(.footnote.weight(.medium).monospacedDigit())
                .frame(width: 66, alignment: .trailing)
        }
    }
}

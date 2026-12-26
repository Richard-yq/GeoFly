import GeoFlyCore
import SwiftUI

struct ModeCard: View {
    @Bindable var model: AppModel

    var body: some View {
        Group {
            switch model.mode {
            case .teleport: TeleportCard(model: model)
            case .route: RouteCard(model: model)
            case .joystick: JoystickCard(model: model)
            }
        }
        .padding(16)
        .frame(width: 372)
        .glass(RoundedRectangle(cornerRadius: 30, style: .continuous))
    }
}

struct Hint: View {
    let icon: String, text: String
    var body: some View {
        Label(text, systemImage: icon)
            .font(.system(size: 13, weight: .medium)).foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, minHeight: 30)
    }
}

struct TeleportCard: View {
    @Bindable var model: AppModel

    var body: some View {
        if let pin = model.pin {
            VStack(spacing: 14) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(pin.title).font(.system(size: 17, weight: .semibold)).lineLimit(1)
                        if !pin.subtitle.isEmpty {
                            Text(pin.subtitle).font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1)
                        }
                        Text(pin.coordinate.text).font(.system(size: 12).monospacedDigit())
                            .foregroundStyle(.secondary).textSelection(.enabled)
                    }
                    Spacer()
                    StarButton(model: model, place: pin).font(.system(size: 17))
                }
                Button { model.teleport() } label: { Label("傳送到這裡", systemImage: "location.fill") }
                    .buttonStyle(PrimaryButton())
                    .disabled(!model.isReady)
            }
        } else {
            Hint(icon: "hand.tap", text: "點一下地圖，選擇要去的地方")
        }
    }
}

struct RouteCard: View {
    @Bindable var model: AppModel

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
                    .font(.system(size: 12).monospacedDigit()).foregroundStyle(.secondary)
                }
            } else if model.routePath.count > 1 {
                HStack {
                    summary
                    Spacer()
                    editButtons
                }
                HStack {
                    Picker("", selection: $model.loopMode) {
                        Text("單程").tag(LoopMode.once)
                        Text("來回").tag(LoopMode.backAndForth)
                        Text("循環").tag(LoopMode.loop)
                    }
                    .pickerStyle(.segmented).labelsHidden().fixedSize()
                    Spacer()
                    Toggle("沿道路", isOn: $model.followRoads).toggleStyle(.switch).controlSize(.small)
                }
            } else if model.waypoints.isEmpty {
                Hint(icon: "hand.tap", text: "依序點地圖，加入路線上的點")
            } else {
                HStack {
                    Text(model.isRouting ? "正在規劃路線…" : "再點一個位置").font(.system(size: 13, weight: .medium))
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
                .disabled(!model.isReady || model.routePath.count < 2 || model.isRouting)
                if model.walker != nil {
                    Button { model.stopRoute() } label: { Image(systemName: "stop.fill") }
                        .buttonStyle(RoundButton()).help("停止路線").accessibilityLabel("停止路線")
                }
            }
        }
    }

    private var summary: some View {
        let length = zip(model.routePath, model.routePath.dropFirst()).reduce(0) { $0 + $1.0.distance(to: $1.1) }
        let minutes = Int((length / (model.speed / 3.6) / 60).rounded(.up))
        return VStack(alignment: .leading, spacing: 2) {
            Text(distance(length)).font(.system(size: 17, weight: .semibold))
            Text("約 \(minutes >= 60 ? "\(minutes / 60) 小時 \(minutes % 60) 分" : "\(minutes) 分鐘")・\(model.waypoints.count) 個點")
                .font(.system(size: 12)).foregroundStyle(.secondary)
        }
    }

    private var editButtons: some View {
        HStack(spacing: 8) {
            if model.isRouting { ProgressView().controlSize(.small) }
            Button { model.undoWaypoint() } label: { Image(systemName: "arrow.uturn.backward") }
                .help("移除上一個點").accessibilityLabel("移除上一個點")
            Button { model.clearRoute() } label: { Image(systemName: "trash") }
                .help("清除路線").accessibilityLabel("清除路線")
        }
        .buttonStyle(RoundButton())
    }

    private func distance(_ metres: Double) -> String {
        metres < 1000 ? "\(Int(metres)) 公尺" : String(format: "%.1f 公里", metres / 1000)
    }
}

struct JoystickCard: View {
    @Bindable var model: AppModel

    var body: some View {
        VStack(spacing: 14) {
            HStack(spacing: 18) {
                Pad(model: model).disabled(!model.canSteer).opacity(model.canSteer ? 1 : 0.4)
                VStack(alignment: .leading, spacing: 6) {
                    Text(model.canSteer ? "拖曳搖桿移動" : "選擇起點").font(.system(size: 17, weight: .semibold))
                    Text(model.canSteer ? "也可以按住方向鍵或 W A S D"
                         : model.isReady ? "點一下地圖，選擇起點" : model.device.message)
                        .font(.system(size: 12)).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            SpeedControl(model: model)
        }
    }
}

struct Pad: View {
    let model: AppModel
    private let radius: CGFloat = 38

    var body: some View {
        let v = model.steering
        ZStack {
            Circle().fill(.primary.opacity(0.07))
            Circle().strokeBorder(.primary.opacity(0.08))
            Circle().fill(Color.fly.gradient)
                .overlay(Circle().strokeBorder(.white.opacity(0.5)))
                .shadow(color: .black.opacity(0.2), radius: 5, y: 2)
                .frame(width: 44, height: 44)
                .offset(x: v.width * radius, y: v.height * radius)
                .animation(.snappy(duration: 0.15), value: v)
        }
        .frame(width: 120, height: 120)
        .contentShape(Circle())
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { drag in
                    let x = (drag.location.x - 60) / radius, y = (drag.location.y - 60) / radius
                    let length = max(1, hypot(x, y))
                    model.stick = CGSize(width: x / length, height: y / length)
                }
                .onEnded { _ in model.stick = .zero }
        )
        .accessibilityLabel("方向搖桿")
    }
}

struct SpeedControl: View {
    @Bindable var model: AppModel

    var body: some View {
        HStack(spacing: 10) {
            HStack(spacing: 2) {
                ForEach(Pace.allCases) { pace in
                    let on = model.speed == pace.kmh
                    Button { model.speed = pace.kmh } label: {
                        Image(systemName: pace.icon).font(.system(size: 13, weight: .medium))
                            .foregroundStyle(on ? Color.fly : .primary)
                            .frame(width: 34, height: 30)
                            .background(.primary.opacity(on ? 0.09 : 0), in: Capsule())
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain).help(pace.label).accessibilityLabel(pace.label)
                }
            }
            Slider(value: Binding(get: { model.speed }, set: { model.speed = $0.rounded() }), in: 1...120)
                .controlSize(.small).accessibilityLabel("速度")
            Text("\(Int(model.speed)) km/h").font(.system(size: 12, weight: .medium).monospacedDigit())
                .frame(width: 62, alignment: .trailing)
        }
    }
}

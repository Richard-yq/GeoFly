import SwiftUI

struct InstallSheet: View {
    @Bindable var installer: IPhoneInstaller
    let phone: Phone
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("安裝到\(phone.name)").font(.system(size: 20, weight: .bold))
            switch installer.state {
            case .idle: intro
            case .working(let step):
                HStack(spacing: 10) { ProgressView().controlSize(.small); Text("\(step)…") }
                Text("第一次可能要幾分鐘。請讓 iPhone 保持解鎖；如果 macOS 詢問鑰匙圈，請輸入 Mac 密碼並按「永遠允許」。")
                    .foregroundStyle(.secondary)
            case .done(let needsTrust): finished(needsTrust)
            case .failed(let reason):
                Label(reason, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red)
                Button("再試一次") { installer.install(on: phone) }.buttonStyle(PrimaryButton())
            }
            if !installer.isWorking {
                Button("關閉") { dismiss() }.buttonStyle(.plain).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
            }
        }
        .font(.system(size: 13))
        .fixedSize(horizontal: false, vertical: true)
        .padding(24)
        .frame(width: 400)
        .interactiveDismissDisabled(installer.isWorking)
        .onAppear { installer.reset() }
    }

    @ViewBuilder private var intro: some View {
        Text("裝好後，iPhone 不用接 Mac 就能改變位置。").foregroundStyle(.secondary)
        VStack(alignment: .leading, spacing: 8) {
            Label("這台 Mac 已安裝 Xcode，並登入 Apple ID（免費的就可以）", systemImage: "hammer")
            Label("第一次請用傳輸線接上 iPhone，並解鎖", systemImage: "cable.connector")
            Label("你的 Apple ID 會登記這個 App 和這支 iPhone", systemImage: "person.badge.key")
        }
        Button("開始安裝") { installer.install(on: phone) }.buttonStyle(PrimaryButton())
    }

    @ViewBuilder private func finished(_ needsTrust: Bool) -> some View {
        Label("安裝完成", systemImage: "checkmark.circle.fill").font(.system(size: 15, weight: .semibold)).foregroundStyle(.green)
        VStack(alignment: .leading, spacing: 8) {
            if needsTrust {
                Text("1. 在 iPhone 打開「設定 › 一般 › VPN 與裝置管理」，點你的 Apple ID，按「信任」。")
                Text("2. 打開 GeoFly，照著「連線設定」完成通道。")
            } else {
                Text("在 iPhone 打開 GeoFly 就能使用。第一次請照著「連線設定」完成通道。")
            }
            if let end = installer.expiry[phone.id] {
                Text("簽章到 \(end.formatted(date: .long, time: .omitted))，到期前請再安裝一次，資料會保留。").foregroundStyle(.secondary)
            }
        }
    }
}

/// The iPhone section of the connection panel.
struct InstallSection: View {
    @Bindable var model: AppModel
    let open: (Phone) -> Void

    var body: some View {
        if let phone = model.phones.first(where: { $0.id == model.selectedPhone }) {
            let end = model.installer.expiry[phone.id]
            VStack(alignment: .leading, spacing: 10) {
                Divider()
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("iPhone 版 GeoFly").font(.system(size: 14, weight: .semibold))
                        Text(detail(end)).font(.system(size: 12))
                            .foregroundStyle(end.map { $0.timeIntervalSinceNow < 2 * 86400 } == true ? .orange : .secondary)
                    }
                    Spacer()
                    Button(end == nil ? "安裝" : "更新") { open(phone) }.disabled(model.installer.isWorking)
                }
                if end != nil {
                    Toggle(isOn: $model.installer.autoRenew) {
                        Text("到期前自動續簽").font(.system(size: 13)).frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .toggleStyle(.switch).controlSize(.small)
                    Text("GeoFly 開著，且找得到 iPhone 時，會在到期前兩天重新安裝。").font(.system(size: 12)).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private func detail(_ end: Date?) -> String {
        guard let end else { return "不用接 Mac，直接在手機上使用" }
        return end < .now ? "簽章已到期，請更新" : "可用到 \(end.formatted(.dateTime.month().day()))"
    }
}

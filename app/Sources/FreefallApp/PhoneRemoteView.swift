import FreefallCore
import SwiftUI

/// The QR code a phone scans, with the address under it.
struct PhoneRemoteQR: View {
    @ObservedObject var remote: PhoneRemoteServer
    var size: CGFloat = 168

    var body: some View {
        VStack(spacing: 8) {
            if let image = remote.qrImage, let address = remote.address {
                Image(nsImage: image).interpolation(.none).resizable().frame(width: size, height: size)
                    .padding(8)
                    .background(RoundedRectangle(cornerRadius: 10).fill(.white))
                    .accessibilityLabel("手机遥控二维码")
                Text("http://\(address)/").font(T.mono).foregroundStyle(P.ink2).textSelection(.enabled)
            } else {
                Text(remote.problem ?? "正在启动…").font(T.callout).foregroundStyle(P.ink2)
                    .frame(width: size + 16, height: 60)
            }
        }
    }
}

/// "已连接" while a paired phone asked for something in the last few seconds.
struct PhoneRemoteLink: View {
    @ObservedObject var remote: PhoneRemoteServer

    static func text(seen: Date?, now: Date) -> String {
        guard let seen, now.timeIntervalSince(seen) < 12 else { return "等待手机扫码" }
        return "手机已连接"
    }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 2)) { ctx in
            Text(Self.text(seen: remote.phoneSeen, now: ctx.date))
        }
    }
}

/// Settings > 手机遥控: the switch, the QR code and what it means.
struct PhoneRemoteSection: View {
    @ObservedObject var remote = PhoneRemoteServer.shared

    var body: some View {
        Section(header: FormHeader("手机遥控")) {
            Toggle(isOn: $remote.on) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("用手机遥控这台 Mac")
                    Text("手机和 Mac 连同一个 Wi-Fi，扫码打开网页就能发任务、看进度、确认和停止。不用装 App，不经过任何服务器。")
                        .font(T.callout).foregroundStyle(P.ink2).fixedSize(horizontal: false, vertical: true)
                }
            }
            if remote.on {
                HStack(alignment: .top, spacing: 16) {
                    PhoneRemoteQR(remote: remote)
                    VStack(alignment: .leading, spacing: 6) {
                        PhoneRemoteLink(remote: remote).font(T.label).foregroundStyle(P.ink)
                        Text("用手机相机或微信扫一扫。点输入框后，可以用手机键盘上的麦克风说话。")
                            .font(T.callout).foregroundStyle(P.ink2).fixedSize(horizontal: false, vertical: true)
                        Text("二维码就是钥匙：拿到它的人在同一个 Wi-Fi 下能让这台 Mac 执行任务。不要截图发给别人，只在信得过的 Wi-Fi 下打开。")
                            .font(T.callout).foregroundStyle(P.ink2).fixedSize(horizontal: false, vertical: true)
                        Button("更换配对码") { remote.resetKey() }.buttonStyle(LinkButton())
                            .help("换码后，之前扫过码的手机都要重新扫")
                    }
                }
                .padding(.vertical, 4)
            }
        }
    }
}

/// The popover's row: the switch, and the QR code one click away.
struct PhoneRemoteRow: View {
    @ObservedObject var remote = PhoneRemoteServer.shared
    @State private var showQR = false

    var body: some View {
        HStack(spacing: 8) {
            Circle().fill(remote.on && remote.address != nil ? P.canopy : P.ink3).frame(width: 6, height: 6)
            VStack(alignment: .leading, spacing: 1) {
                Text("手机遥控").font(T.label).foregroundStyle(P.ink)
                Group {
                    if !remote.on {
                        Text("扫码后用手机发任务、看进度")
                    } else if let problem = remote.problem {
                        Text(problem)
                    } else {
                        PhoneRemoteLink(remote: remote)
                    }
                }
                .font(T.caption).foregroundStyle(P.ink2).lineLimit(1)
            }
            Spacer()
            if remote.on {
                Button("二维码") { showQR = true }.buttonStyle(LinkButton())
                    .popover(isPresented: $showQR, arrowEdge: .bottom) {
                        VStack(spacing: 8) {
                            PhoneRemoteQR(remote: remote)
                            Text("手机和 Mac 连同一个 Wi-Fi 后扫码").font(T.caption).foregroundStyle(P.ink2)
                        }
                        .padding(14)
                    }
            }
            Toggle("", isOn: $remote.on)
                .toggleStyle(.switch).controlSize(.small).labelsHidden()
                .accessibilityLabel("手机遥控")
        }
    }
}

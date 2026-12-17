import FreefallCore
import SwiftUI

/// Settings > 手机遥控: push to the phone. One channel, its key, and in plain
/// words what leaves this Mac when it is on.
struct PhoneNotifySection: View {
    @ObservedObject var notifier = PhoneNotifier.shared
    @State private var target = ""
    @State private var secret = ""
    @State private var note: String?

    private var hint: String {
        switch notifier.channel {
        case .off: return ""
        case .bark: return "Bark 的 key，或 App 里显示的推送地址"
        case .feishu: return "飞书群自定义机器人的 Webhook 地址"
        case .wecom: return "企业微信群机器人的 Webhook 地址或 key"
        }
    }

    private var sends: String {
        notifier.details
            ? "发出去的内容：任务原文的前 \(PhoneNotify.maxTaskCharacters) 个字，回答、出错原因或待确认那一步的前 \(PhoneNotify.maxDetailCharacters) 个字，以及手机遥控页在局域网里的地址。"
            : "发出去的内容：只有“完成、中断、卡住、等你确认”这类一句话，以及手机遥控页在局域网里的地址。"
    }

    var body: some View {
        Section(header: FormHeader("推送到手机")) {
            Picker(selection: $notifier.channel) {
                ForEach(PhoneNotify.Channel.allCases, id: \.self) { Text($0.title).tag($0) }
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text("任务完成、中断、卡住或等你确认时提醒")
                    Text("人不在电脑前也能知道。确认仍然在手机遥控页或电脑上点，推送只负责叫你。")
                        .font(T.callout).foregroundStyle(P.ink2).fixedSize(horizontal: false, vertical: true)
                }
            }
            .onChange(of: notifier.channel) {
                target = ""
                secret = ""
                note = nil
            }
            if notifier.channel != .off {
                let saved = notifier.hasTarget(notifier.channel)
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        SecureField(saved ? "已保存，粘贴新的可替换" : hint, text: $target)
                        Button("存储") {
                            note = notifier.saveTarget(target, for: notifier.channel)
                            if note == nil { target = "" }
                        }
                        .disabled(target.trimmingCharacters(in: .whitespaces).isEmpty)
                        if saved { Button("删除") { notifier.removeTarget(notifier.channel) } }
                    }
                    if notifier.channel == .feishu {
                        HStack {
                            SecureField(notifier.hasFeishuSecret ? "签名密钥已保存" : "签名密钥（机器人开了签名校验才填）", text: $secret)
                            Button("存储") {
                                notifier.saveFeishuSecret(secret)
                                secret = ""
                            }
                            .disabled(secret.trimmingCharacters(in: .whitespaces).isEmpty)
                        }
                    }
                    if let note { Text(note).font(T.callout).foregroundStyle(.red) }
                }
                .id(notifier.secretsVersion)
                Toggle(isOn: $notifier.details) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("推送里带任务和回答的文字")
                        Text("关掉后推送只说发生了什么，不带任何任务内容。").font(T.callout).foregroundStyle(P.ink2)
                    }
                }
                HStack {
                    Button("发一条测试") { notifier.sendTest() }.disabled(!saved)
                    if let result = notifier.lastResult { Text(result).font(T.callout).foregroundStyle(P.ink2) }
                }
                Text("推送会经过\(notifier.channel.recipient)。\(sends)不发截图，不发配对码。地址和密钥保存在登录钥匙串中，不写入文件或日志。电脑睡眠时不会推送。")
                    .font(T.callout).foregroundStyle(P.ink2).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

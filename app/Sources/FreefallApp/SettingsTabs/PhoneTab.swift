import SwiftUI

/// Settings > 手机遥控: pairing by QR code, pushes to the phone, and
/// everything else the phone can do.
struct PhoneTab: View {
    @ObservedObject var state: AppState

    var body: some View {
        Form {
            PhoneRemoteSection()
            PhoneTypingSection()
            howTo
            PhoneNotifySection()
            // New phone sections go here.
        }
    }

    var howTo: some View {
        Section(header: FormHeader("怎么用")) {
            step(1, "打开上面的开关", "这台 Mac 会显示一个二维码。")
            step(2, "手机连同一个 Wi-Fi，扫码", "用相机或微信扫一扫，在浏览器里打开网页。")
            step(3, "在手机上发任务", "打字或用键盘上的麦克风说话，进度、确认和停止都在这个网页里。")
            step(4, "或者切到“打字到电脑”", "先在 Mac 上点一下要输入的地方，再对手机说话，文字直接打到光标处。")
        }
    }

    func step(_ n: Int, _ title: String, _ help: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text("\(n)").font(T.label.monospacedDigit()).foregroundStyle(P.canopy)
                .frame(width: 20, height: 20)
                .background(Circle().fill(P.canopySoft))
            SettingLabel(title, help: help)
        }
        .accessibilityElement(children: .combine)
    }
}

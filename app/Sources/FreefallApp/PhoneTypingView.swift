import ApplicationServices
import SwiftUI

/// Settings > 手机遥控: "打字到电脑", the part that came from VoiceBridge-CC.
struct PhoneTypingSection: View {
    @ObservedObject var typist = PhoneTypist.shared
    @ObservedObject var remote = PhoneRemoteServer.shared

    var body: some View {
        Section(header: FormHeader("打字到电脑")) {
            Toggle(isOn: $typist.on) {
                SettingLabel("手机说话，文字打到这台 Mac 的光标处",
                             help: "在手机网页上切到“打字到电脑”，用手机键盘上的麦克风说话。文字直接打进 Mac 最前面的 App，打过去之后还能在手机上改。这个模式只打字，不经过模型，也不受“只起草不发送”限制：打什么、按不按回车都由手机决定。")
            }
            if typist.on {
                Toggle(isOn: $typist.restoresClipboard) {
                    SettingLabel("打完后恢复剪贴板", help: "文字是用粘贴打进去的。约 1 秒后把你原来复制的内容放回去。")
                }
                if !AXIsProcessTrusted() {
                    Text("自由飞还没有辅助功能权限，文字只会复制到剪贴板，要自己按 Command+V。权限和控制电脑用的是同一个，不用另外再开。")
                        .font(T.callout).foregroundStyle(P.ink2).fixedSize(horizontal: false, vertical: true)
                }
                if !remote.on {
                    Text("先打开上面的“用手机遥控这台 Mac”，扫码后才能用。")
                        .font(T.callout).foregroundStyle(P.ink2).fixedSize(horizontal: false, vertical: true)
                }
            }
            Text("VoiceBridge 的功能已经并入自由飞，可以不再单独开 VoiceBridge。两个同时开也不冲突：自由飞会自动换一个端口，各用各的二维码。")
                .font(T.callout).foregroundStyle(P.ink2).fixedSize(horizontal: false, vertical: true)
            Text("拿到二维码的人在同一个 Wi-Fi 下，能往这台 Mac 最前面的 App 里打字并按回车。不放心就关掉这个开关，手机遥控的其他功能不受影响。")
                .font(T.callout).foregroundStyle(P.ink2).fixedSize(horizontal: false, vertical: true)
        }
    }
}

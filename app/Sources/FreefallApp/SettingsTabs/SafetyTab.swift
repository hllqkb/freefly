import FreefallClient
import FreefallCore
import SwiftUI

/// Settings > 安全与隐私: what Freefly asks before doing, what leaves this
/// Mac, what the model may see, and the macOS permissions.
struct SafetyTab: View {
    @ObservedObject var state: AppState
    @ObservedObject var appNotes: AppNotesModel
    @StateObject var mic = MicrophonePermission()

    var body: some View {
        Form {
            confirmation
            control
            GuardrailsSection()  // 禁碰应用、只起草不发送 (GuardrailsView.swift)
            sharing
            modelSees
            permissions
        }
        .onAppear { appNotes.refresh() }
    }

    var confirmation: some View {
        Section(header: FormHeader("操作确认")) {
            Toggle(isOn: $state.confirmRisky) {
                SettingLabel("发送、删除、付款或输入密码前询问",
                             help: "关闭后，Freefly 仅在退出 App、关闭窗口或标签页前询问。")
            }
            Stepper(value: $state.countdown, in: 1...10) {
                HStack(alignment: .firstTextBaseline) {
                    SettingLabel("倒计时", help: "确认请求的等待时间。如果没有选择“立即执行”，Freefly 会放弃此操作。")
                    Spacer()
                    Text("\(state.countdown) 秒").font(T.body.monospacedDigit()).foregroundStyle(P.ink2).fixedSize()
                }
            }
        }
    }

    var control: some View {
        Section(header: FormHeader("接管与停止")) {
            Toggle(isOn: $state.driveConsent) {
                SettingLabel("允许接管模式", help: "接管模式会使用你的鼠标和键盘。连按两次 Esc 即可停止。")
            }
            LabeledContent {
                Text("连按两次 Esc，始终有效").foregroundStyle(P.ink2)
            } label: {
                SettingLabel("停止")
            }
            VStack(alignment: .leading, spacing: 6) {
                Picker(selection: $state.pointerTolerance) {
                    ForEach(PointerTolerance.allCases, id: \.self) { Text($0.title).tag($0) }
                } label: {
                    SettingLabel("指针移动容差")
                }
                .pickerStyle(.segmented)
                HelpText(state.pointerTolerance.note + " 接管和演练模式均适用。")
            }
        }
    }

    var sharing: some View {
        Section(header: FormHeader("哪些数据会离开这台 Mac")) {
            Picker(selection: $state.captureMode) {
                Text("整个屏幕").tag(CaptureMode.screen)
                Text("隐私模式：单个 App").tag(CaptureMode.app)
            } label: {
                SettingLabel("共享范围")
            }
            if state.captureMode == .app {
                Picker(selection: $state.privateApp) {
                    Text("选择 App").tag("")
                    ForEach(SettingsView.appChoices(state.privateApp), id: \.self) { Text($0).tag($0) }
                } label: {
                    SettingLabel("共享的 App")
                }
            }
            VStack(alignment: .leading, spacing: 6) {
                Text(state.sendingText + "。").font(T.callout.weight(.medium)).foregroundStyle(P.ink)
                    .fixedSize(horizontal: false, vertical: true)
                HelpText(state.captureMode == .screen
                         ? "Freefly 运行时，你当前显示器上的所有窗口、你的语音和当前 App 的文字都会发送给模型。"
                         : "只发送所选 App 的窗口，其他区域会被遮黑。Freefly 也只会读取和操作这个 App。")
                if state.companion.memoryEnabled {
                    HelpText(state.shownRecipients.isEmpty ? Disclosure.memoryLocal : Disclosure.memorySent)
                }
                if appNotes.answer.enabled, !appNotes.answer.apps.isEmpty {
                    HelpText(Disclosure.appNotesLine(recipient: state.notesRecipient))
                }
            }
        }
    }

    var modelSees: some View {
        Section(header: FormHeader("模型可见的内容")) {
            Toggle(isOn: $state.letModelSeeFreefall) {
                SettingLabel("让模型看到 Freefly", help: "关闭后，截屏会隐藏小助手、浮动提示和菜单栏弹窗。")
            }
        }
    }

    var permissions: some View {
        Section(header: FormHeader("权限")) {
            let granted = state.currentPermissions()
            permissionRow("屏幕录制", granted.screenRecordingWorks) {
                PermissionsModel.open("Privacy_ScreenCapture")
            }
            permissionRow(ControlPermission.name(), granted.accessibility) {
                PermissionsModel.open("Privacy_Accessibility")
            }
            if let note = ControlPermission.note() { HelpText(note) }
            if let stale = InputReadiness.staleGrantNote(granted) { HelpText(stale) }
            permissionRow("麦克风", mic.status == .authorized,
                          button: mic.status == .notDetermined ? "允许" : "打开") {
                Task { await mic.resolve { PermissionsModel.open("Privacy_Microphone") } }
            }
            .disabled(mic.requesting)
            .onAppear { mic.refresh() }
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                mic.refresh()
            }
        }
    }

    func permissionRow(_ name: String, _ ok: Bool, button: String = "打开", action: @escaping () -> Void) -> some View {
        LabeledContent {
            HStack(spacing: 8) {
                HStack(spacing: 4) {
                    Image(systemName: ok ? "checkmark.circle.fill" : "circle").foregroundStyle(ok ? P.landed : P.ink3)
                    Text(ok ? "已允许" : "未允许").font(T.caption).foregroundStyle(ok ? P.ink2 : P.ink3)
                }
                .accessibilityElement(children: .combine)
                Button(button, action: action)
            }
        } label: {
            SettingLabel(name)
        }
    }
}

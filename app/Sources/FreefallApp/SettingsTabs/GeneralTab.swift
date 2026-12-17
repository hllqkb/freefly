import FreefallClient
import FreefallCore
import SwiftUI

/// Settings > 通用: how the app starts and how it behaves on screen.
struct GeneralTab: View {
    @ObservedObject var state: AppState
    @ViewState var launchAtLogin = false
    @ViewState var launchNote: String?

    var body: some View {
        Form {
            startup
            behaviour
            buddy
            drawing
            setup
        }
    }

    var startup: some View {
        Section(header: FormHeader("启动")) {
            Toggle(isOn: Binding(get: { launchAtLogin }, set: { on in
                state.loginItem.set(on)
                launchAtLogin = state.loginItem.isOn
                launchNote = state.loginItem.note
            })) {
                SettingLabel("登录时打开 Freefly", help: launchNote)
            }
            Toggle(isOn: $state.updateDaily) {
                SettingLabel("每天检查一次更新",
                             help: "检查 GitHub 上是否有签名的新版本，下载前会征得你的同意。关闭后，可右键点按菜单栏图标，选择“检查更新”。")
            }
        }
        .onAppear {
            launchAtLogin = state.loginItem.isOn
            launchNote = state.loginItem.note
        }
    }

    var behaviour: some View {
        Section(header: FormHeader("行为")) {
            VStack(alignment: .leading, spacing: 8) {
                SettingLabel("操作模式")
                ModeSegments(mode: $state.mode, driveAllowed: state.driveConsent)
                HelpText(state.mode.note)
            }
            LabeledContent {
                LabeledSlider(value: $state.speed, low: "谨慎", high: "快速", step: 0.5, accessibilityLabel: "速度")
            } label: {
                SettingLabel("速度", help: "谨慎模式会在每一步后等待屏幕稳定。")
            }
        }
    }

    var buddy: some View {
        Section(header: FormHeader("小助手")) {
            Toggle(isOn: $state.showBuddy) { SettingLabel("显示小助手") }
            Toggle(isOn: $state.followCursor) { SettingLabel("空闲时跟随我的指针") }
            Picker(selection: $state.cursorSpeed) {
                Text("慢").tag(Theme.Buddy.Speed.slow)
                Text("正常").tag(Theme.Buddy.Speed.normal)
                Text("快").tag(Theme.Buddy.Speed.fast)
            } label: {
                SettingLabel("指针速度")
            }
            .pickerStyle(.segmented)
        }
    }

    var drawing: some View {
        Section(header: FormHeader("屏幕标注")) {
            Toggle(isOn: $state.drawingOn) {
                SettingLabel("允许 Freefly 在屏幕上标注",
                             help: "可画方框、箭头，标出步骤，显示便笺和回答。点按标注可将其移除，按 Esc 可全部清除。")
            }
            Toggle(isOn: $state.drawingsVisible) {
                SettingLabel("让模型看到自己的标注",
                             help: "开启后，模型可通过截屏检查标注的位置。隐私模式下截屏始终隐藏标注。")
            }
        }
    }

    var setup: some View {
        Section(header: FormHeader("初始设置")) {
            LabeledContent {
                Button("重新运行使用引导") { state.runOnboarding() }
                    .accessibilityHint("从头开始引导，保留现有设置和授权。")
            } label: {
                SettingLabel("使用引导", help: "从头走一遍引导，现有设置和授权都会保留。")
            }
        }
    }
}

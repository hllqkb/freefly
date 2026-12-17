import FreefallClient
import FreefallCore
import SwiftUI

/// Settings > 快捷键.
struct ShortcutsTab: View {
    @ObservedObject var state: AppState

    var body: some View {
        Form {
            talk
            stop
        }
    }

    var talk: some View {
        Section(header: FormHeader("说话与命令框")) {
            LabeledContent {
                ShortcutRecorder(current: state.companion.talk, others: [state.companion.stop, state.companion.open],
                                 clearable: false) { s in
                    if let s { state.companion.talk = s }
                }
            } label: {
                SettingLabel("按住说话", help: "在任意 App 中按住说话，松开后发送。")
            }
            if let note = state.shortcutNote { HelpText(note, color: P.cutaway) }
            if state.companion.talk != .defaultTalk {
                Button("恢复 ⌃Space") { state.companion.talk = .defaultTalk }.buttonStyle(LinkButton())
            }
            LabeledContent {
                ShortcutRecorder(current: state.companion.open, others: [state.companion.talk, state.companion.stop],
                                 clearable: true) { s in
                    state.companion.open = s
                }
            } label: {
                SettingLabel("打开命令框")
            }
            if let note = state.openShortcutNote { HelpText(note, color: P.cutaway) }
        }
    }

    var stop: some View {
        Section {
            LabeledContent { Keycap(text: "Esc Esc") } label: { SettingLabel("停止所有操作") }
            LabeledContent {
                ShortcutRecorder(current: state.companion.stop, others: [state.companion.talk, state.companion.open],
                                 clearable: true) { s in
                    state.companion.stop = s
                }
            } label: {
                SettingLabel("其他停止快捷键")
            }
            LabeledContent {
                HStack { Keycap(text: "Return"); Keycap(text: "Esc") }
            } label: {
                SettingLabel("确认 / 取消")
            }
        } header: {
            FormHeader("停止与确认")
        } footer: {
            FormFooter("连按两次 Esc 始终可以停止所有操作。无法使用 macOS 已占用的快捷键，例如聚焦搜索、截屏和切换 App。")
        }
    }
}

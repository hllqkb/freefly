import FreefallClient
import FreefallCore
import SwiftUI

/// Settings > 记忆与指令: what Freefly remembers about you, and the
/// instructions you give it for one app.
struct MemoryTab: View {
    @ObservedObject var state: AppState
    @ObservedObject var appNotes: AppNotesModel
    @ViewState var memoryContents = MemoryStore.Contents()
    @ViewState var noteApp = ""
    @ViewState var noteText = ""
    /// The app whose notes Remove is about to delete (asks first).
    @ViewState var removeNotesApp: String?

    var body: some View {
        Form {
            memory
            notes
            addNote
        }
    }

    var memory: some View {
        Section(header: FormHeader("记忆")) {
            Toggle(isOn: $state.companion.memoryEnabled) {
                SettingLabel("记住我最近的任务和偏好",
                             help: "仅保存在这台 Mac 的 ~/.freefly/memory.json 中，只有你能读取。每次请求会附上一份简短摘要，供所选模型规划任务。其余记忆保留在本机。")
            }
            if memoryContents.isEmpty {
                HelpText("还没有记忆。", color: P.ink3)
            } else {
                ForEach(memoryContents.preferences) { e in
                    LabeledContent("偏好") { Text(e.text).font(T.callout).lineLimit(2).textSelection(.enabled) }
                }
                ForEach(memoryContents.tasks) { e in
                    LabeledContent("任务") { Text(e.text).font(T.callout).lineLimit(1).truncationMode(.middle).textSelection(.enabled) }
                }
            }
            LabeledContent {
                Button("清除记忆") {
                    state.clearMemory()
                    memoryContents = state.memory.load()
                }
                .disabled(memoryContents.isEmpty)
            } label: {
                SettingLabel("清除", help: "删除这台 Mac 上保存的全部记忆。")
            }
        }
        .onAppear { memoryContents = state.memory.load() }
    }

    /// Per-app notes (#143): the brain keeps them and sends an app's notes
    /// only while that app is the one Freefly works in or the one in front.
    var notes: some View {
        Section {
            if !appNotes.answer.enabled {
                HelpText("大脑配置已关闭 App 专属指令（app_notes = false），不会发送任何指令。", color: P.ink3)
            }
            if appNotes.answer.appNames.isEmpty {
                HelpText("还没有指令。", color: P.ink3)
            }
            ForEach(appNotes.answer.appNames, id: \.self) { app in
                LabeledContent(app) {
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 2) {
                            // Keyed by position, never by the text: two equal notes
                            // would make SwiftUI log a fault that quotes them.
                            ForEach(Array((appNotes.answer.apps[app] ?? []).enumerated()), id: \.offset) { _, line in
                                Text(line).font(T.callout).lineLimit(2).textSelection(.enabled)
                            }
                        }
                        Button("移除") { removeNotesApp = app }
                            .disabled(appNotes.working)
                    }
                }
            }
        } header: {
            FormHeader("App 专属指令")
        } footer: {
            VStack(alignment: .leading, spacing: 4) {
                FormFooter("为某个 App 设置指令，例如在邮件中如何署名。只有当该 App 位于最前方或 Freefly 正在其中工作时，请求才会附上这些指令。指令无法关闭操作确认。")
                FormFooter(Disclosure.appNotesLine(recipient: state.notesRecipient))
            }
        }
        .confirmationDialog(
            "移除\(removeNotesApp ?? "这个 App")的所有指令？",
            isPresented: Binding(get: { removeNotesApp != nil }, set: { if !$0 { removeNotesApp = nil } }),
            titleVisibility: .visible
        ) {
            Button("移除所有指令", role: .destructive) {
                if let app = removeNotesApp { appNotes.remove(app: app) }
                removeNotesApp = nil
            }
            Button("取消", role: .cancel) { removeNotesApp = nil }
        } message: {
            Text("将删除这个 App 的所有指令。此操作无法撤销。")
        }
        .onAppear {
            appNotes.refreshChoices()
            appNotes.refresh()
        }
    }

    var addNote: some View {
        Section(header: FormHeader("添加指令")) {
            Picker(selection: $noteApp) {
                Text("选择正在运行的 App").tag("")
                ForEach(appNotes.choices, id: \.self) { Text($0).tag($0) }
            } label: {
                SettingLabel("App")
            }
            TextField("指令", text: $noteText, prompt: Text("输入一行，最多 200 个字符"))
            HStack {
                if let why = appNotes.error { HelpText(why, color: P.cutaway) }
                Spacer()
                Button("添加指令") {
                    appNotes.add(app: noteApp, note: noteText) { ok in if ok { noteText = "" } }
                }
                .disabled(appNotes.working || noteApp.isEmpty || noteText.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
    }
}

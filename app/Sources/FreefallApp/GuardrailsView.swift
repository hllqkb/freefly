import AppKit
import FreefallClient
import FreefallCore
import SwiftUI

/// Runs one brain command (`guard --json`, `receipts --json`) with the
/// brain's own Python, off the main thread, as AppNotesModel does.
enum BrainTool {
    static let work = DispatchQueue(label: "ai.freefly.brain-tool")
    /// Off for `--render-ui`: no brain command runs while drawing screenshots.
    static var enabled = true

    static func run(_ arguments: [String], done: @escaping (Data?) -> Void) {
        guard let cmd = try? BrainLaunch.pythonCommand(
            arguments, install: BrainProcess.readInstall(), bundlePath: Bundle.main.bundleURL.path,
            uvCandidates: BrainProcess.uvCandidates, exists: { FileManager.default.fileExists(atPath: $0) })
        else { return done(nil) }
        let runner = UpdateCheck.Runner(command: cmd)
        work.async {
            let out = runner.run(arguments, timeout: 30)
            DispatchQueue.main.async { done(out) }
        }
    }
}

/// 禁碰应用 and 只起草不发送: the brain keeps the lists; this shows and
/// edits them, and hands the blocked list to the client (BlockedApps), which
/// blacks those windows out of frames and refuses input to them.
final class GuardrailsModel: ObservableObject {
    static let shared = GuardrailsModel()
    @Published private(set) var answer = Guardrails.Answer()
    @Published private(set) var error: String?
    @Published private(set) var working = false
    @Published private(set) var loaded = false

    func refresh() { run(Guardrails.listArguments) }
    func set(kind: String, id: String, on: Bool) { run(Guardrails.setArguments(kind: kind, id: id, on: on)) }
    func add(kind: String, app: String, name: String?, done: @escaping (Bool) -> Void = { _ in }) {
        run(Guardrails.addArguments(kind: kind, app: app, name: name), done: done)
    }

    /// Sample lists for `--render-ui`, which asks no brain.
    func show(_ sample: Guardrails.Answer) {
        answer = sample
        loaded = true
    }

    private func run(_ arguments: [String], done: @escaping (Bool) -> Void = { _ in }) {
        guard BrainTool.enabled, !working else { return done(false) }
        working = true
        BrainTool.run(arguments) { [weak self] out in
            guard let self else { return }
            self.working = false
            if let got = out.flatMap(Guardrails.parse) {
                self.answer = got
                self.error = got.ok ? nil : got.error
                self.loaded = true
                BlockedApps.shared.lists = got.client
                done(got.ok)
            } else {
                self.error = "大脑进程没有响应，名单暂时用内置的默认值。"
                done(false)
            }
        }
    }
}

/// Settings > 安全与隐私: both lists, each entry with its own switch.
struct GuardrailsSection: View {
    @ObservedObject var model = GuardrailsModel.shared
    @State private var addKind = "blocked"
    @State private var addApp = ""
    @State private var choices: [(name: String, bundle: String)] = []

    var body: some View {
        Group {
            Section(header: FormHeader("禁碰应用")) {
                Text("这些 App Freefly 不会点、不会输入、也不会打开；它们的窗口在发给模型的截图里会被涂黑。默认包含支付、银行和密码管理器。")
                    .font(T.callout).foregroundStyle(P.ink2).fixedSize(horizontal: false, vertical: true)
                rows(model.answer.blocked, kind: "blocked")
            }
            Section(header: FormHeader("只起草不发送")) {
                Text("在这些聊天和发帖 App 里，Freefly 只把内容写进输入框，不会按回车、发送快捷键或“发送”按钮。写完后它会说“已写好，等你按发送”。")
                    .font(T.callout).foregroundStyle(P.ink2).fixedSize(horizontal: false, vertical: true)
                rows(model.answer.draft, kind: "draft")
            }
            Section(header: FormHeader("添加 App")) {
                Picker("加到", selection: $addKind) {
                    Text("禁碰应用").tag("blocked")
                    Text("只起草不发送").tag("draft")
                }
                Picker("App", selection: $addApp) {
                    Text("选择正在运行的 App").tag("")
                    ForEach(choices, id: \.bundle) { Text($0.name).tag($0.bundle) }
                }
                Button("添加") {
                    let name = choices.first { $0.bundle == addApp }?.name
                    model.add(kind: addKind, app: addApp, name: name) { ok in if ok { addApp = "" } }
                }
                .disabled(model.working || addApp.isEmpty)
                if let why = model.error { Text(why).font(T.callout).foregroundStyle(.red) }
            }
        }
        .onAppear {
            model.refresh()
            choices = Self.runningApps()
        }
    }

    @ViewBuilder func rows(_ rows: [Guardrails.Row], kind: String) -> some View {
        if rows.isEmpty {
            Text(model.loaded ? "名单是空的。" : "正在读取名单…").font(T.callout).foregroundStyle(P.ink3)
        }
        ForEach(rows) { row in
            Toggle(isOn: Binding(get: { row.on }, set: { model.set(kind: kind, id: row.id, on: $0) })) {
                HStack(spacing: 6) {
                    Text(row.name)
                    if !row.isDefault { Text("自己加的，关掉即移除").font(T.caption).foregroundStyle(P.ink3) }
                }
            }
            .disabled(model.working)
        }
    }

    /// Regular running apps with a bundle id, Freefly itself left out.
    static func runningApps() -> [(name: String, bundle: String)] {
        var seen = Set<String>()
        return NSWorkspace.shared.runningApplications.compactMap { app -> (name: String, bundle: String)? in
            guard app.activationPolicy == .regular, let id = app.bundleIdentifier, id != Bundle.main.bundleIdentifier,
                  let name = app.localizedName, seen.insert(id).inserted else { return nil }
            return (name, id)
        }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
}

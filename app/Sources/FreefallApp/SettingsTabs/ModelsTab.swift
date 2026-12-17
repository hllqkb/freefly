import FreefallClient
import FreefallCore
import SwiftUI

/// Settings > 模型: which model does the work, its key, and (under 高级)
/// the brain process that talks to it.
struct ModelsTab: View {
    @ObservedObject var state: AppState
    @StateObject var quota = QuotaModel()
    @ViewState var keyDraft = KeychainDraft()
    @ViewState var keyAccount: String
    @ViewState var advancedOpen: Bool

    init(state: AppState) {
        self.state = state
        // Open when the brain cannot be reached: the address and Retry are what the user needs.
        var failed = false
        if case .unreachable = state.status { failed = true }
        _advancedOpen = ViewState(initialValue: failed)
        // The key row starts on the selected provider's key, not always OpenAI's.
        _keyAccount = ViewState(initialValue: Self.keyAccount(provider: state.provider) ?? "OPENAI_API_KEY")
    }

    static func keyAccount(provider: String) -> String? {
        BrainLaunch.providers.first { $0.name == provider }?.keyAccount
    }

    var body: some View {
        Form {
            model
            backups
            keys
            LocalProxyRow(state: state)
            advanced
        }
        .onAppear { refreshQuota() }
    }

    // MARK: - 备用模型 (docs/quota.md)

    /// The chosen model first, then the backups in the order they are tried.
    var chainSpecs: [String] { [state.providerSpec] + state.backupNames.map(Quota.spec) }

    /// Saved keys of the chosen model and its backups, for the one-shot
    /// `quota` command (never arguments, files or logs).
    var quotaKeys: [String: String] {
        let accounts = [BrainLaunch.provider(named: state.provider).keyAccount].compactMap { $0 }
            + Quota.keyAccounts(backups: state.backupNames)
        return KeychainStore.keys(for: accounts)
    }

    func refreshQuota() {
        quota.refresh(provider: state.providerSpec, backups: state.backupNames.map(Quota.spec), keys: quotaKeys)
    }

    func setBackups(_ names: [String]) {
        state.setBackups(names)
        refreshQuota()
    }

    var backups: some View {
        Section {
            backupRow(spec: state.providerSpec, title: BrainLaunch.provider(named: state.provider).displayName,
                      badge: "首选", index: nil)
            let names = state.backupNames
            ForEach(Array(names.enumerated()), id: \.element) { i, name in
                backupRow(spec: Quota.spec(name), title: BrainLaunch.provider(named: name).displayName,
                          badge: "备用 \(i + 1)", index: i)
            }
            .onMove { from, to in
                var moved = names
                moved.move(fromOffsets: from, toOffset: to)
                setBackups(moved)
            }
            HStack(spacing: 10) {
                let addable = Quota.addable(listed: names, selected: state.provider, hasKey: state.keyIsSaved)
                Menu("添加备用模型") {
                    ForEach(addable, id: \.self) { name in
                        Button(BrainLaunch.provider(named: name).displayName) { setBackups(names + [name]) }
                    }
                }
                .fixedSize()
                .disabled(addable.isEmpty)
                if state.storedBackups != nil {
                    Button("恢复默认") {
                        state.setBackups(nil)
                        refreshQuota()
                    }
                }
                Spacer()
                Button("刷新状态") { refreshQuota() }
            }
            if names.isEmpty {
                HelpText("还没有备用模型。再存一家服务商的密钥（下方“API 密钥”），就可以在这里加为备用。")
            }
            if let error = quota.error { HelpText(error, color: P.cutaway) }
        } header: {
            FormHeader("备用模型")
        } footer: {
            FormFooter("首选模型额度用完、请求太频繁或密钥不可用时，Freefly 会在任务中自动换到下一家，并在菜单栏窗口里说明；出问题的那家过一会儿再试（限流约 1 分钟，额度用完 30 分钟）。备用模型会收到屏幕内容，所以会列在数据说明里。默认只加入有免费模型或免费额度的智谱、火山方舟、阿里云百炼；硅基流动的视觉模型按量计费，需要手动添加。这几家都没有能用模型密钥查询余额的接口，所以这里只显示状态，不显示余额。")
        }
    }

    /// One model of the chain: status dot, name and model, the status in
    /// words, then 测试, and for a backup the order buttons and 移除.
    func backupRow(spec: String, title: String, badge: String, index: Int?) -> some View {
        let names = state.backupNames
        let (text, level) = Quota.status(quota.rows[spec])
        let color: Color = {
            switch level {
            case .good: return P.landed
            case .waiting: return P.hold
            case .bad: return P.cutaway
            case .idle: return P.ink3
            }
        }()
        return HStack(spacing: 8) {
            Circle().fill(color).frame(width: 7, height: 7)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(title).font(T.body).foregroundStyle(P.ink)
                    Text(badge).font(T.caption).foregroundStyle(P.ink3)
                }
                Text(spec.split(separator: ":", maxSplits: 1).last.map(String.init) ?? spec)
                    .font(T.mono).foregroundStyle(P.ink3).lineLimit(1).truncationMode(.middle)
                Text(quota.tested[spec].map { "测试：" + Quota.testText($0) } ?? text)
                    .font(T.caption).foregroundStyle(P.ink2).lineLimit(2)
            }
            Spacer(minLength: 8)
            if quota.testing == spec {
                ProgressView().controlSize(.small)
            } else {
                Button("测试") {
                    quota.test(spec, provider: state.providerSpec, backups: names.map(Quota.spec), keys: quotaKeys)
                }
                .disabled(quota.testing != nil)
            }
            if let index {
                Button { setBackups(Quota.moved(names, from: index, by: -1)) } label: { Image(systemName: "chevron.up") }
                    .disabled(index == 0).accessibilityLabel("上移 \(title)")
                Button { setBackups(Quota.moved(names, from: index, by: 1)) } label: { Image(systemName: "chevron.down") }
                    .disabled(index == names.count - 1).accessibilityLabel("下移 \(title)")
                Button { setBackups(names.filter { $0 != names[index] }) } label: { Image(systemName: "minus.circle") }
                    .accessibilityLabel("移除 \(title)")
            }
        }
        .accessibilityElement(children: .contain)
    }

    var model: some View {
        Section(header: FormHeader("模型")) {
            Picker(selection: Binding(get: { state.provider }, set: { name in
                state.provider = name
                state.model = ModelChoice.preselectedModel(provider: name)
                if let account = Self.keyAccount(provider: name) { keyAccount = account }
                state.brainSettingsChanged()
            })) {
                ForEach(BrainLaunch.providers, id: \.name) { Text($0.displayName).tag($0.name) }
            } label: {
                SettingLabel("服务商")
            }
            LabeledContent {
                TextField("", text: $state.model).font(T.mono).textFieldStyle(.roundedBorder).frame(width: 220)
                    .labelsHidden()
                    .onSubmit { state.brainSettingsChanged() }
                    .accessibilityLabel("模型")
            } label: {
                SettingLabel("模型", help: "填模型名称，按回车生效。")
            }
            ModelPicksNote(provider: state.provider, model: state.model)
            ChatGPTPlanRow(state: state)
        }
    }

    var keys: some View {
        Section {
            Picker(selection: $keyAccount) {
                ForEach(BrainLaunch.keyAccounts, id: \.self) { Text($0).font(T.mono) }
            } label: {
                SettingLabel("密钥")
            }
            .onChange(of: keyAccount) { _, _ in
                keyDraft = KeychainDraft()
            }
            if KeychainStore.has(account: keyAccount) && !keyDraft.replacing {
                LabeledContent {
                    Button("替换") { keyDraft.beginReplacement() }
                } label: {
                    Label("已存入钥匙串", systemImage: "checkmark.circle.fill").foregroundStyle(P.ink)
                        .symbolRenderingMode(.palette).foregroundStyle(P.landed)
                }
            } else {
                HStack {
                    SecureField("粘贴密钥", text: $keyDraft.value)
                    Button("存储") {
                        if keyDraft.save(using: { KeychainStore.save($0, account: keyAccount) }) {
                            state.keySaved(account: keyAccount)
                        }
                    }.disabled(!keyDraft.canSave)
                }
            }
            if keyDraft.saveFailed { HelpText("无法存入钥匙串，请重试。", color: P.cutaway) }
        } header: {
            FormHeader("API 密钥")
        } footer: {
            FormFooter("密钥保存在登录钥匙串中。Freefly 仅通过环境变量将所选模型的密钥和语音用的 OpenAI 密钥交给它在本机启动的大脑进程。密钥不会经网络传输，也不会写入文件或日志。存储密钥或更换模型后，该进程会重新启动。手动启动或远程运行的大脑进程使用各自的环境变量。")
        }
    }

    /// The brain process: most people never change it, so it stays folded
    /// with its connection state in the label.
    var advanced: some View {
        Section(header: FormHeader("高级")) {
            DisclosureGroup(isExpanded: $advancedOpen) {
                LabeledContent {
                    HStack(spacing: 8) {
                        TextField("", text: $state.brainURL).font(T.mono).textFieldStyle(.roundedBorder).frame(width: 260)
                            .labelsHidden()
                            .accessibilityLabel("大脑进程地址")
                        if case .unreachable = state.status { Button("重试") { state.connect() } }
                    }
                } label: {
                    SettingLabel("地址")
                }
                if let note = state.brainNote {
                    HelpText(note).textSelection(.enabled)
                }
                Toggle(isOn: $state.autoStartBrain) {
                    SettingLabel("自动启动大脑进程",
                                 help: "本机大脑地址没有响应时，Freefly 会使用你选择的模型和密钥启动大脑进程。")
                }
            } label: {
                HStack {
                    SettingLabel("大脑进程", help: "在本机运行、替你和模型对话的后台程序。一般不用改。")
                    Spacer()
                    statusDot
                }
            }
        }
    }

    var statusDot: some View {
        let (text, color): (String, Color) = {
            switch state.status {
            case .connected: return ("已连接", P.landed)
            case .connecting: return ("正在连接", P.hold)
            case .unreachable: return ("无法连接", P.cutaway)
            case .off: return ("未连接", P.ink3)
            }
        }()
        return HStack(spacing: 5) {
            Circle().fill(color).frame(width: 6, height: 6)
            Text(text).font(T.caption).foregroundStyle(P.ink2)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Settings > 模型 > 本地代理 (upstream Freefall PR #1602): the brain Freefly
/// starts gets HTTP(S)_PROXY for 127.0.0.1:<port>; loopback stays direct.
struct LocalProxyRow: View {
    @ObservedObject var state: AppState
    @ViewState private var draft = ""

    private var saved: String { state.localProxyPort.map { String($0) } ?? "" }
    static func parsePort(_ draft: String) -> UInt16? {
        let input = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard input.utf8.allSatisfy({ (48...57).contains($0) }),
              let value = UInt16(input), value > 0 else { return nil }
        return value
    }
    private var port: UInt16? { Self.parsePort(draft) }
    private var valid: Bool { draft.isEmpty || port != nil }

    var body: some View {
        Section(header: FormHeader("本地代理")) {
            LabeledContent {
                HStack {
                    TextField("端口", text: $draft).labelsHidden()
                        .textFieldStyle(.roundedBorder).frame(width: 90)
                        .accessibilityLabel("本地 HTTP 代理端口")
                    Button("应用") {
                        state.setLocalProxyPort(port)
                        draft = saved
                    }
                    .disabled(!valid || port == state.localProxyPort || state.proxyChangeBlocked != nil)
                }
            } label: {
                SettingLabel("127.0.0.1 上的端口",
                             help: "访问模型需要走本机代理时才填，例如 7890。国内模型一般不用填。")
            }
            HelpText(!valid ? "请填 1 到 65535 之间的端口，或留空。"
                : state.proxyChangeBlocked ?? "只对 Freefly 自己启动的大脑生效（包括它调用的 Codex CLI），本机地址不走代理。清空后点“应用”恢复默认。应用时会重启大脑。")
        }
        .onAppear { draft = saved }
        .onChange(of: saved) { _, value in draft = value }
    }
}

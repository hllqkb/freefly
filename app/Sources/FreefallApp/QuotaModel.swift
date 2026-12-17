import AppKit
import FreefallClient
import FreefallCore

/// Settings > 模型 > 备用模型: runs the brain's `quota --json` with its own
/// Python (the bundled one first), off the main thread, and keeps what it
/// answered. The brain keeps the status (~/.freefly/quota.json); this only
/// shows it and runs the "测试" request.
final class QuotaModel: ObservableObject {
    @Published private(set) var rows: [String: Quota.Row] = [:]  // by spec
    @Published private(set) var error: String?
    /// The spec being tested now, and what the last test of each spec said.
    @Published private(set) var testing: String?
    @Published private(set) var tested: [String: Quota.Test] = [:]
    private var working = false
    private let work = DispatchQueue(label: "ai.freefly.quota")
    private let appPath: String

    init(appPath: String = Bundle.main.bundleURL.path) {
        self.appPath = appPath
    }

    /// Off for `--render-ui`: no brain command runs while drawing screenshots.
    static var enabled = true

    /// `keys`: the saved keys of the listed providers, as environment
    /// variables of that one process (as the brain the app starts gets them).
    func refresh(provider: String, backups: [String], keys: [String: String]) {
        run(Quota.listArguments(provider: provider, backups: backups), keys: keys, test: nil)
    }

    func test(_ spec: String, provider: String, backups: [String], keys: [String: String]) {
        run(Quota.testArguments(provider: provider, backups: backups, test: spec), keys: keys, test: spec)
    }

    private func run(_ arguments: [String], keys: [String: String], test: String?) {
        guard Self.enabled, !working else { return }
        guard let cmd = try? BrainLaunch.pythonCommand(
            arguments, install: BrainProcess.readInstall(), bundlePath: appPath,
            uvCandidates: BrainProcess.uvCandidates, exists: { FileManager.default.fileExists(atPath: $0) })
        else {
            error = BrainLaunch.notInstalledMessage
            return
        }
        working = true
        testing = test
        var env = BrainLaunch.childEnvironment(base: ProcessInfo.processInfo.environment, keys: keys)
        env.removeValue(forKey: "FREEFALL_EXIT_WITH_APP")  // a one-shot command, not a brain
        let runner = UpdateCheck.Runner(command: cmd, environment: env)
        work.async { [weak self] in
            let got = runner.run(arguments, timeout: 45).flatMap(Quota.parse)
            DispatchQueue.main.async {
                guard let self else { return }
                self.working = false
                self.testing = nil
                guard let got else {
                    self.error = "大脑进程没有响应，请稍后重试。"
                    return
                }
                self.error = got.ok ? nil : got.error
                if got.ok { self.rows = Dictionary(got.rows.map { ($0.spec, $0) }, uniquingKeysWith: { a, _ in a }) }
                if let t = got.test { self.tested[t.spec] = t }
            }
        }
    }
}

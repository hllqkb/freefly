import Foundation

/// Blocked apps (禁碰应用) and draft-only apps (只起草不发送). The brain keeps
/// both lists and decides every line (src/freefall/safety/guardrails.py);
/// Settings > 安全与隐私 shows and edits them through its `guard --json` command,
/// and the client uses the flat `client` lists to keep blocked apps' windows
/// out of frames and to refuse input to them.
///
/// Matching follows public issue #150 and PR #266 by giampaolocasolla
/// (walidboulanouar/freefall): bundle ids compare case-insensitively and a
/// helper of a listed app (`id.x`, `id-x`) counts.
public enum Guardrails {
    public struct Row: Decodable, Equatable, Identifiable, Sendable {
        public var id: String
        public var name: String
        public var isDefault: Bool
        public var on: Bool

        enum CodingKeys: String, CodingKey {
            case id, name, on
            case isDefault = "default"
        }

        public init(id: String, name: String, isDefault: Bool, on: Bool) {
            self.id = id
            self.name = name
            self.isDefault = isDefault
            self.on = on
        }
    }

    /// The entries that are on, flattened and lower-cased by the brain.
    public struct Lists: Decodable, Equatable, Sendable {
        public var blocked_bundles: [String] = []
        public var blocked_names: [String] = []
        public var blocked_name_parts: [String] = []
        public var blocked_titles: [String] = []
        public var title_hosts: [String] = []

        public init(blocked_bundles: [String] = [], blocked_names: [String] = [], blocked_name_parts: [String] = [],
                    blocked_titles: [String] = [], title_hosts: [String] = []) {
            self.blocked_bundles = blocked_bundles
            self.blocked_names = blocked_names
            self.blocked_name_parts = blocked_name_parts
            self.blocked_titles = blocked_titles
            self.title_hosts = title_hosts
        }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            func list(_ k: CodingKeys) -> [String] { (try? c.decode([String].self, forKey: k)) ?? [] }
            blocked_bundles = list(.blocked_bundles)
            blocked_names = list(.blocked_names)
            blocked_name_parts = list(.blocked_name_parts)
            blocked_titles = list(.blocked_titles)
            title_hosts = list(.title_hosts)
        }

        enum CodingKeys: String, CodingKey {
            case blocked_bundles, blocked_names, blocked_name_parts, blocked_titles, title_hosts
        }

        static func key(_ s: String?) -> String {
            var k = (s ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if k.hasSuffix(".app") { k.removeLast(4) }
            return k.trimmingCharacters(in: .whitespaces)
        }

        /// A browser (or WeChat), where a window's title names the site.
        public func hostsTitles(bundle: String?) -> Bool {
            let b = Self.key(bundle)
            return !b.isEmpty && title_hosts.contains(b)
        }

        /// True when the app (by bundle id or shown name) is on the blocked list.
        public func blocksApp(bundle: String?, name: String?) -> Bool {
            let b = Self.key(bundle), n = Self.key(name)
            if !b.isEmpty, blocked_bundles.contains(where: { b == $0 || b.hasPrefix($0 + ".") || b.hasPrefix($0 + "-") }) {
                return true
            }
            guard !n.isEmpty else { return false }
            return blocked_names.contains(n) || blocked_name_parts.contains { !$0.isEmpty && n.contains($0) }
        }

        /// True when one window is a blocked one: its app is blocked, or it
        /// is a browser (or WeChat) window whose title names a blocked site.
        public func blocksWindow(bundle: String?, name: String?, title: String?) -> Bool {
            if blocksApp(bundle: bundle, name: name) { return true }
            guard let title, !title.isEmpty, hostsTitles(bundle: bundle) else { return false }
            let t = title.lowercased()
            return blocked_titles.contains { !$0.isEmpty && t.contains($0) }
        }
    }

    /// Until the brain has answered: password managers and payment apps, so
    /// a frame captured in the first second is masked too.
    public static let fallback = Lists(
        blocked_bundles: ["com.1password.1password", "com.agilebits.onepassword7", "com.bitwarden.desktop",
                          "org.keepassxc.keepassxc", "com.apple.passwords", "com.apple.keychainaccess", "com.apple.passbook"],
        blocked_names: ["支付宝", "alipay", "1password", "bitwarden", "keepassxc", "passwords", "密码", "keychain access", "钥匙串访问"],
        blocked_name_parts: ["支付宝", "alipay", "银行", "网银", "bank", "云闪付", "paypal"],
        blocked_titles: ["支付宝", "收银台", "微信支付", "网上银行", "个人网银", "云闪付"],
        title_hosts: ["com.apple.safari", "com.google.chrome", "com.microsoft.edgemac", "org.mozilla.firefox",
                      "company.thebrowser.browser", "com.tencent.xinwechat"])

    /// What `guard --json` prints.
    public struct Answer: Decodable, Equatable, Sendable {
        public var ok: Bool
        public var error: String?
        public var blocked: [Row]
        public var draft: [Row]
        public var client: Lists

        public init(ok: Bool = true, error: String? = nil, blocked: [Row] = [], draft: [Row] = [], client: Lists = fallback) {
            self.ok = ok
            self.error = error
            self.blocked = blocked
            self.draft = draft
            self.client = client
        }
    }

    public static func parse(_ output: Data) -> Answer? {
        let lines = String(decoding: output, as: UTF8.self).split(separator: "\n")
        guard let last = lines.last(where: { $0.hasPrefix("{") }) else { return nil }
        return try? JSONDecoder().decode(Answer.self, from: Data(last.utf8))
    }

    public static let module = ["-m", "freefall.cli", "guard", "--json"]
    public static var listArguments: [String] { module + ["list"] }
    public static func setArguments(kind: String, id: String, on: Bool) -> [String] {
        module + [on ? "on" : "off", "--", kind, id]
    }
    public static func addArguments(kind: String, app: String, name: String?) -> [String] {
        module + ["add"] + (name.map { ["--name", $0] } ?? []) + ["--", kind, app]
    }

    /// The client's refusal for a line aimed at a blocked app.
    public static func refusal(_ name: String) -> String { "blocked_app: \(name)" }
}

/// Run receipts (运行回执): what a task was asked to do and what ran. The
/// brain writes them (src/freefall/receipts.py); the app reads them with
/// `receipts --json`. After public issue #144 and PR #499 by Naman123935.
public enum Receipts {
    public struct Step: Codable, Equatable, Identifiable, Sendable {
        public var n: Int
        public var line: String
        public var app: String
        public var result: String
        public var detail: String
        public var id: Int { n }

        public var resultTitle: String {
            switch result {
            case "ok": return "已执行"
            case "confirmed": return "你确认后执行"
            case "denied": return "已拒绝"
            case "blocked": return "禁碰应用，未执行"
            case "draft": return "只起草，未发送"
            case "skipped": return "已跳过"
            default: return "失败"
            }
        }

        public var refused: Bool { ["denied", "blocked", "draft"].contains(result) }
    }

    public struct Receipt: Codable, Equatable, Identifiable, Sendable {
        public var id: String
        public var started_at: String
        public var ended_at: String
        public var duration_s: Double
        public var request: String
        public var mode: String
        public var model: String
        public var status: String
        public var summary: String
        public var steps: [Step]
        public var refused: [String]
        public var draft: String
        public var apps: [String]
        public var start_shot: String
        public var end_shot: String

        public var statusTitle: String {
            switch status {
            case "done": return draft.isEmpty ? "已完成" : "已写好，等你发送"
            case "asked": return "在等你回答"
            case "stopped": return "已停止"
            case "timeout": return "超时"
            case "max_turns": return "没做完"
            case "unverified": return "未确认完成"
            default: return "出错了"
            }
        }

        public var started: Date? { ISO8601DateFormatter().date(from: started_at) }
    }

    public struct Answer: Decodable, Sendable {
        public var ok: Bool
        public var error: String?
        public var receipts: [Receipt]
    }

    public static func parse(_ output: Data) -> Answer? {
        let lines = String(decoding: output, as: UTF8.self).split(separator: "\n")
        guard let last = lines.last(where: { $0.hasPrefix("{") }) else { return nil }
        return try? JSONDecoder().decode(Answer.self, from: Data(last.utf8))
    }

    public static func listArguments(limit: Int = 30) -> [String] {
        ["-m", "freefall.cli", "receipts", "--json", "--limit", String(limit)]
    }

    /// What the phone page gets of the newest receipt: no typed text, no pictures.
    public struct Brief: Codable, Equatable, Sendable {
        public var request: String
        public var status: String
        public var summary: String
        public var seconds: Int
        public var model: String
        public var steps: Int
        public var apps: [String]
        public var refused: [String]

        public init(_ r: Receipt) {
            request = String(r.request.prefix(200))
            status = r.statusTitle
            summary = String(r.summary.prefix(300))
            seconds = Int(r.duration_s.rounded())
            model = r.model
            steps = r.steps.count
            apps = Array(r.apps.prefix(8))
            refused = r.refused.prefix(8).map { String($0.prefix(160)) }
        }
    }
}

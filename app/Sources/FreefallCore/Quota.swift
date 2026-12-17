import Foundation

/// Free-quota keeper (docs/quota.md): the backup models the brain moves to
/// when the chosen one is out of quota, limits the rate or refuses the key.
/// The brain does the switching and keeps the status (src/freefall/quota.py);
/// this is the app's part: which backups, in which order, and the words.
public enum Quota {
    /// One row of `quota --json`: a planner spec and how its last calls went.
    /// Times are epoch seconds. `balance` is not read: no service has a
    /// balance API that works with the model key, so the brain sends null.
    public struct Row: Decodable, Equatable, Sendable, Identifiable {
        public var spec: String
        public var vendor: String
        public var name: String
        /// ok | cooling | error | unused
        public var state: String
        public var key: Bool
        public var in_chain: Bool
        public var last_ok: Double?
        public var last_error: Double?
        /// rate | quota | auth
        public var error_kind: String?
        public var error_text: String?
        public var cooldown_until: Double?
        public var id: String { spec }
    }

    /// The outcome of `quota --test SPEC`: one short request to that model.
    public struct Test: Decodable, Equatable, Sendable {
        public var spec: String
        public var ok: Bool
        public var kind: String?
        public var error: String?
        public var ms: Double?
    }

    public struct Answer: Decodable, Equatable, Sendable {
        public var ok: Bool
        public var error: String?
        public var chain: [String]
        public var rows: [Row]
        public var test: Test?
    }

    /// The last JSON line of the tool's output, or nil.
    public static func parse(_ output: Data) -> Answer? {
        let lines = String(decoding: output, as: UTF8.self).split(separator: "\n")
        guard let last = lines.last(where: { $0.hasPrefix("{") }) else { return nil }
        return try? JSONDecoder().decode(Answer.self, from: Data(last.utf8))
    }

    /// Vendors added as backups without being asked, in this order, when
    /// their key is saved (src/freefall/quota.py AUTO_FALLBACK): the ones
    /// with a free model or a free quota. SiliconFlow's vision models are
    /// billed per token, so it is a backup only when the user adds it.
    public static let autoVendors = ["zhipu", "ark", "bailian"]

    /// Providers that can be a backup: a hosted service with a key.
    public static var candidates: [BrainLaunch.Provider] { BrainLaunch.providers.filter { $0.keyAccount != nil } }

    /// The backups in order, as provider names. `stored`: the list the user
    /// arranged (nil = never touched: the free domestic services whose key
    /// is saved). The chosen provider, unknown names and providers without a
    /// saved key are left out; each name once.
    public static func backups(stored: [String]?, selected: String, hasKey: (String) -> Bool) -> [String] {
        let chosen = BrainLaunch.provider(named: selected).name
        let wanted = stored ?? autoVendors.compactMap { v in candidates.first { $0.vendor == v }?.name }
        var out: [String] = []
        for name in wanted {
            guard let p = candidates.first(where: { $0.name == name }), p.name != chosen,
                  let account = p.keyAccount, hasKey(account), !out.contains(p.name) else { continue }
            out.append(p.name)
        }
        return out
    }

    /// Providers the user can still add: a saved key, not chosen, not listed.
    public static func addable(listed: [String], selected: String, hasKey: (String) -> Bool) -> [String] {
        let chosen = BrainLaunch.provider(named: selected).name
        return candidates.filter { p in
            p.name != chosen && !listed.contains(p.name) && p.keyAccount.map(hasKey) == true
        }.map(\.name)
    }

    /// A backup runs its provider's default model.
    public static func spec(_ name: String) -> String { BrainLaunch.spec(provider: name, model: "") }

    /// `serve --fallback a:b,c:d`; an empty list turns the brain's own
    /// automatic backups off, so the app's list is the whole truth.
    public static func serveArguments(backups names: [String]) -> [String] {
        ["--fallback", names.map(spec).joined(separator: ",")]
    }

    /// Keychain accounts of the backups, handed to the brain the app starts.
    public static func keyAccounts(backups names: [String]) -> [String] {
        names.compactMap { BrainLaunch.provider(named: $0).keyAccount }
    }

    static let module = ["-m", "freefall.cli", "quota", "--json"]

    /// `quota --json` for the chosen model and its backups.
    public static func listArguments(provider: String, backups: [String]) -> [String] {
        module + ["--provider", provider, "--fallback", backups.joined(separator: ",")]
    }

    /// The same, after one short request to `test`.
    public static func testArguments(provider: String, backups: [String], test: String) -> [String] {
        listArguments(provider: provider, backups: backups) + ["--test", test]
    }

    /// A move the list allows: `index` with its neighbour `by` rows away.
    public static func moved(_ names: [String], from index: Int, by offset: Int) -> [String] {
        let target = index + offset
        guard names.indices.contains(index), names.indices.contains(target) else { return names }
        var out = names
        out.swapAt(index, target)
        return out
    }

    /// A vendor's name as the app shows it ("智谱"), else the brain's.
    public static func displayName(spec: String, fallback: String? = nil) -> String {
        let vendor = spec.split(separator: ":", maxSplits: 1).first.map { $0.lowercased() } ?? ""
        if let p = BrainLaunch.providers.first(where: { $0.vendor == vendor }) { return p.displayName }
        return fallback ?? (vendor.isEmpty ? spec : vendor)
    }

    /// One line for the popover and the phone: "智谱额度用完，已换到火山方舟".
    public static func notice(_ m: ModelSwitched) -> String {
        let old = displayName(spec: m.from, fallback: m.from_name)
        let new = displayName(spec: m.to, fallback: m.to_name)
        switch m.reason {
        case "quota": return "\(old)额度用完，已换到\(new)"
        case "rate": return "\(old)请求太频繁，已换到\(new)"
        case "auth": return "\(old)密钥不可用，已换到\(new)。请在“设置”>“模型”中检查密钥"
        case "cooldown": return "\(old)暂时不可用，本次使用\(new)"
        default: return "\(old)无法响应，已换到\(new)"
        }
    }

    public enum Level: Equatable, Sendable { case good, waiting, bad, idle }

    /// The status dot and the words next to it.
    public static func status(_ row: Row?, now: Date = Date()) -> (text: String, level: Level) {
        guard let row else { return ("尚未查询", .idle) }
        if !row.key { return ("没有密钥", .bad) }
        switch row.state {
        case "ok":
            return ("正常，上次成功 \(ago(row.last_ok, now: now))", .good)
        case "cooling":
            let left = max(0, (row.cooldown_until ?? 0) - now.timeIntervalSince1970)
            return ("\(problem(row.error_kind))，\(minutes(left))后再试", row.error_kind == "auth" ? .bad : .waiting)
        case "error":
            return ("\(problem(row.error_kind))（\(ago(row.last_error, now: now))）", row.error_kind == "auth" ? .bad : .waiting)
        default:
            return ("还没用过", .idle)
        }
    }

    public static func problem(_ kind: String?) -> String {
        switch kind {
        case "quota": return "额度用完"
        case "rate": return "请求太频繁"
        case "auth": return "密钥不可用"
        default: return "出错"
        }
    }

    /// What a finished test says.
    public static func testText(_ t: Test) -> String {
        if t.ok { return "可用" + (t.ms.map { "，\(Int($0)) 毫秒" } ?? "") }
        if let kind = t.kind { return problem(kind) }
        return "失败：\((t.error ?? "没有回应").prefix(80))"
    }

    static func minutes(_ seconds: Double) -> String {
        seconds < 60 ? "\(max(1, Int(seconds.rounded(.up)))) 秒" : "\(Int((seconds / 60).rounded(.up))) 分钟"
    }

    static func ago(_ t: Double?, now: Date) -> String {
        guard let t else { return "未知" }
        let s = max(0, now.timeIntervalSince1970 - t)
        if s < 60 { return "刚刚" }
        if s < 3600 { return "\(Int(s / 60)) 分钟前" }
        if s < 86400 { return "\(Int(s / 3600)) 小时前" }
        return "\(Int(s / 86400)) 天前"
    }
}

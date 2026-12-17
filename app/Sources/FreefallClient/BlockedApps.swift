import AppKit
import CoreGraphics
import FreefallCore

/// The blocked-app list as the client enforces it (禁碰应用): which windows
/// are painted black before a frame leaves this Mac, and which apps refuse
/// input. The app sets `lists` from the brain's `guard --json`; until then
/// the built-in fallback applies. The brain's safety gate decides every line
/// too (src/freefall/safety/guardrails.py); this is the copy at the app itself.
public final class BlockedApps: @unchecked Sendable {
    public static let shared = BlockedApps()

    private let lock = NSLock()
    private var _lists = Guardrails.fallback
    public var lists: Guardrails.Lists {
        get { lock.lock(); defer { lock.unlock() }; return _lists }
        set { lock.lock(); _lists = newValue; lock.unlock() }
    }

    /// One on-screen window as the window server lists it.
    public struct Window: Equatable, Sendable {
        public var pid: pid_t
        public var layer: Int
        public var bounds: CGRect
        public var title: String?
    }

    /// Replaceable in tests.
    var windows: () -> [Window] = { BlockedApps.onScreenWindows() }
    var app: (pid_t) -> (bundle: String?, name: String?) = { pid in
        let a = NSRunningApplication(processIdentifier: pid)
        return (a?.bundleIdentifier, a?.localizedName)
    }

    static func onScreenWindows() -> [Window] {
        guard let info = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]
        else { return [] }
        return info.compactMap { w in
            guard let pid = (w[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value,
                  let b = w[kCGWindowBounds as String] as? NSDictionary,
                  let r = CGRect(dictionaryRepresentation: b as CFDictionary), r.width >= 8, r.height >= 8 else { return nil }
            return Window(pid: pid, layer: (w[kCGWindowLayer as String] as? Int) ?? 0, bounds: r,
                          title: w[kCGWindowName as String] as? String)
        }
    }

    /// Rectangles (Quartz global points) to black out of a whole-screen
    /// frame: every on-screen window of a blocked app (any layer, so its
    /// popovers and menus too) and every browser window whose title names a
    /// blocked site. A blocked window behind another one is blacked out all
    /// the same: too much black, never too little.
    public func windowRects() -> [CGRect] {
        let lists = self.lists
        var known: [pid_t: (bundle: String?, name: String?)] = [:]
        return windows().compactMap { w in
            let a = known[w.pid] ?? app(w.pid)
            known[w.pid] = a
            return lists.blocksWindow(bundle: a.bundle, name: a.name, title: w.title) ? w.bounds : nil
        }
    }

    /// The shown name of the blocked app that owns `pid` (or whose front
    /// window names a blocked site), or nil.
    public func blocked(pid: pid_t?) -> String? {
        guard let pid else { return nil }
        let lists = self.lists
        let a = app(pid)
        if lists.blocksApp(bundle: a.bundle, name: a.name) { return a.name ?? a.bundle ?? "blocked app" }
        guard lists.hostsTitles(bundle: a.bundle) else { return nil }
        // Its frontmost normal window: the first one in the window list.
        guard let front = windows().first(where: { $0.pid == pid && $0.layer == 0 }),
              lists.blocksWindow(bundle: a.bundle, name: a.name, title: front.title) else { return nil }
        return front.title.map { String($0.prefix(40)) } ?? a.name
    }

    /// `open "X"`: X names a blocked app.
    public func blocked(name: String) -> Bool {
        lists.blocksApp(bundle: name, name: name)
    }

    /// The title of `pid`'s front window, only for a browser or WeChat: the
    /// brain's lists name sites by it (client.state `frontmost_title`).
    public func frontTitle(pid: pid_t?, bundle: String?) -> String? {
        guard let pid, lists.hostsTitles(bundle: bundle) else { return nil }
        return windows().first(where: { $0.pid == pid && $0.layer == 0 })?.title.map { String($0.prefix(200)) }
    }
}

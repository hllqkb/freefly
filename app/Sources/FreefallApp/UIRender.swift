import AppKit
import FreefallClient
import FreefallCore
import SwiftUI

/// `FreefallApp --render-ui DIR [--theme light|dark]`: every settings tab, the
/// popover and the history window to PNG, drawn in windows that are never put
/// on screen. Like `--render-onboarding` it is safe next to a running install:
/// settings live in a throwaway suite, the Keychain service is a throwaway
/// one, memory comes from DIR, no brain is started or asked and nothing
/// listens on a port.
@MainActor
enum UIRender {
    static let suite = "ai.freefly.app.ui-render"

    static func run(to dir: String, argv: [String]) -> Bool {
        KeychainStore.service = "ai.freefly.ui-render"
        AppNotesModel.enabled = false
        QuotaModel.enabled = false
        SpeechModels.enabled = false
        BrainTool.enabled = false
        GuardrailsModel.shared.show(Guardrails.Answer(
            blocked: [.init(id: "alipay", name: "支付宝", isDefault: true, on: true),
                      .init(id: "bank", name: "银行和网银", isDefault: true, on: true),
                      .init(id: "passwords", name: "密码管理器", isDefault: true, on: true)],
            draft: [.init(id: "wechat", name: "微信", isDefault: true, on: true),
                    .init(id: "weibo", name: "微博", isDefault: true, on: true)]))
        let out = URL(fileURLWithPath: dir, isDirectory: true)
        try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        guard let store = UserDefaults(suiteName: suite) else { return false }
        store.removePersistentDomain(forName: suite)
        defer { store.removePersistentDomain(forName: suite) }
        AppState.store = store
        AppState.memoryDirectory = out.appendingPathComponent(".memory", isDirectory: true)
        HistoryStore.enabled = false

        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        var dark = false
        if let i = argv.firstIndex(of: "--theme"), i + 1 < argv.count { dark = argv[i + 1] == "dark" }
        app.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        let suffix = dark ? "-dark" : ""
        let state = Shots.sample()

        var ok = true
        for pane in SettingsView.Pane.allCases {
            let view = SettingsView(state: state, pane: pane)
            ok = write(AnyView(view), titled: true, to: out.appendingPathComponent("settings-\(pane.rawValue.lowercased())\(suffix).png")) && ok
        }
        // The same tabs in a tall window, so everything below the fold is drawn too.
        let windowSize = SettingsView.size
        SettingsView.size.height = 1700
        for pane in SettingsView.Pane.allCases {
            let view = SettingsView(state: state, pane: pane)
            ok = write(AnyView(view), titled: true, to: out.appendingPathComponent("settings-\(pane.rawValue.lowercased())-full\(suffix).png")) && ok
        }
        SettingsView.size = windowSize
        ok = write(AnyView(HistoryView(state: state)), titled: true, to: out.appendingPathComponent("history\(suffix).png")) && ok

        func popover() -> AnyView {
            AnyView(PopoverView(state: state)
                .background(P.surface)
                .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.popover))
                .overlay(RoundedRectangle(cornerRadius: Theme.Radius.popover).stroke(P.hairline, lineWidth: 0.5)))
        }
        ok = write(popover(), titled: false, to: out.appendingPathComponent("popover\(suffix).png")) && ok
        state.answer = "找到一个结果：Jev Lindqvist，电话 555-0142。"
        ok = write(popover(), titled: false, to: out.appendingPathComponent("popover-answer\(suffix).png")) && ok
        state.answer = nil
        state.tasks = []
        ok = write(popover(), titled: false, to: out.appendingPathComponent("popover-idle\(suffix).png")) && ok
        return ok
    }

    /// Lay the view out in a window that stays off screen, let SwiftUI settle
    /// (onAppear, measured heights), then draw the window's content to a file.
    static func write(_ view: AnyView, titled: Bool, to file: URL) -> Bool {
        let host = NSHostingController(rootView: view)
        let w = NSWindow(contentViewController: host)
        w.styleMask = titled ? [.titled, .closable, .miniaturizable, .fullSizeContentView] : [.borderless]
        if titled {
            w.titleVisibility = .hidden
            w.titlebarAppearsTransparent = true
        } else {
            w.isOpaque = false
            w.backgroundColor = .clear
        }
        w.setFrameOrigin(NSPoint(x: -30000, y: -30000))
        w.layoutIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.6))
        w.layoutIfNeeded()
        guard let content = w.contentView?.superview ?? w.contentView,
              let rep = content.bitmapImageRepForCachingDisplay(in: content.bounds) else { return false }
        content.cacheDisplay(in: content.bounds, to: rep)
        w.orderOut(nil)
        guard let png = rep.representation(using: .png, properties: [:]), (try? png.write(to: file)) != nil else {
            print("failed \(file.path)")
            return false
        }
        print(file.path)
        return true
    }
}

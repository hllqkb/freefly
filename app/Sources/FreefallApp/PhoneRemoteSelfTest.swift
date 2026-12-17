import AppKit
import CoreImage
import FreefallClient
import FreefallCore
import SwiftUI

/// `Freefall --phone-remote-test DIR [SECONDS]`: phone remote end to end
/// without a phone and without touching the user's setup. Like `--self-test`:
/// settings live in a throwaway defaults suite, the app starts its own brain
/// on a free loopback port with the scripted Demo model (always a dry run),
/// sessions send gray frames and no permission is asked.
///
/// It turns the switch on and writes DIR/remote.json (the page address and
/// the pairing key), then serves for SECONDS so a script can sign requests
/// the way the page does. Creating DIR/ask-confirm shows a confirmation pill
/// (as the brain's confirm.request would); every answer to it is appended to
/// DIR/confirm.log. With DIR/notify.json present before launch, pushes go
/// to the address it names (a local test server). DIR/settings-section.png is the Settings section with
/// the QR code, rendered from the app's own view. "打字到电脑" runs dry:
/// DIR/typing.log records what the keys would have typed.
enum PhoneRemoteSelfTest {
    static let suite = "ai.freefly.app.phoneremotetest"

    static func run(outDir: String, seconds: TimeInterval) {
        let out = URL(fileURLWithPath: outDir, isDirectory: true)
        try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        guard let store = UserDefaults(suiteName: suite) else { exit(2) }
        store.removePersistentDomain(forName: suite)
        store.set("ws://127.0.0.1:\(SelfTest.freePort())/v1/session", forKey: "brainURL")
        store.set("Demo", forKey: "provider")
        AppState.store = store
        AppState.memoryDirectory = out.appendingPathComponent("memory", isDirectory: true)
        HistoryStore.enabled = false

        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let state = AppState.shared
        state.brainKeys = { _ in [:] }
        state.savedKeyAccounts = { [] }
        state.quietSessions = true
        state.showDisclosure = {}
        state.brain.logURL = out.appendingPathComponent("brain.log")
        state.acceptDisclosure()

        let remote = PhoneRemoteServer.shared
        let logURL = out.appendingPathComponent("remote.log")
        remote.log = { append($0 + "\n", to: logURL) }
        remote.logEveryConnection = true
        // "打字到电脑" as a dry run: a stand-in app and text field, no key
        // is posted and the clipboard is not touched. DIR/typing.log gets
        // every replay and what the field holds after it; DIR/front
        // ("pid name bundle-id window") changes the stand-in frontmost app.
        let typist = remote.typist
        let typingLog = out.appendingPathComponent("typing.log")
        typist.dry = PhoneTypist.Dry()
        typist.log = { append("typing " + $0 + "\n", to: logURL) }
        typist.dryLog = { append($0 + "\n", to: typingLog) }
        let frontFile = out.appendingPathComponent("front")
        remote.attach(state)
        remote.on = true

        // DIR/notify.json ({"channel", "target", "secret"}) turns the push
        // on with that address, read from the file instead of the Keychain.
        let notifier = PhoneNotifier.shared
        var notify: [String: String] = [:]
        if let d = try? Data(contentsOf: out.appendingPathComponent("notify.json")),
           let o = try? JSONDecoder().decode([String: String].self, from: d) { notify = o }
        notifier.readSecret = { $0 == PhoneNotify.feishuSecretAccount ? notify["secret"] : notify["target"] }
        notifier.hasSecret = { notifier.readSecret($0) != nil }
        notifier.saveSecret = { _, _ in false }
        notifier.deleteSecret = { _ in }
        notifier.log = { append("push " + $0 + "\n", to: logURL) }
        notifier.channel = PhoneNotify.Channel(rawValue: notify["channel"] ?? "") ?? .off
        notifier.attach(state, remote: remote)

        var written = false
        var confirms = 0
        let confirmLog = out.appendingPathComponent("confirm.log")
        let trigger = out.appendingPathComponent("ask-confirm")
        let model = state.overlay.model
        let deadline = Date().addingTimeInterval(seconds)
        let timer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { _ in
            // No overlay window here, so nothing else advances the pill's countdown.
            model.advance(pointer: .zero)
            if !written, let url = remote.pairURL, let address = remote.address {
                written = true
                // The QR code read back the way a phone camera reads it.
                var decoded: String?
                if let cg = remote.qrImage?.cgImage(forProposedRect: nil, context: nil, hints: nil) {
                    let detector = CIDetector(ofType: CIDetectorTypeQRCode, context: nil, options: [CIDetectorAccuracy: CIDetectorAccuracyHigh])
                    decoded = (detector?.features(in: CIImage(cgImage: cg)).first as? CIQRCodeFeature)?.messageString
                }
                let info: [String: Any] = ["url": url, "address": address, "key": remote.key, "qr_reads_as_url": decoded == url]
                let w = SelfTest.window(Form {
                    PhoneRemoteSection(remote: remote)
                    PhoneTypingSection(typist: typist, remote: remote)
                }.formStyle(.grouped).frame(width: 520, height: 720))
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { SelfTest.png(w, to: out.appendingPathComponent("settings-section.png")) }
                try? JSONSerialization.data(withJSONObject: info, options: [.prettyPrinted, .sortedKeys])
                    .write(to: out.appendingPathComponent("remote.json"))
            }
            if let text = try? String(contentsOf: frontFile, encoding: .utf8) {
                try? FileManager.default.removeItem(at: frontFile)
                let f = text.split(separator: " ").map(String.init)
                if f.count == 4, let pid = Int32(f[0]) {
                    typist.dry?.front = PhoneTyping.Front(pid: pid, name: f[1], bundleID: f[2], window: Int(f[3]))
                    typist.dry?.field = ""
                }
            }
            if FileManager.default.fileExists(atPath: trigger.path) {
                try? FileManager.default.removeItem(at: trigger)
                confirms += 1
                let prior = model.onConfirm
                model.onConfirm = { id, ok in
                    append("\(id) \(ok ? "approved" : "declined")\n", to: confirmLog)
                    prior?(id, ok)
                    model.onConfirm = prior
                }
                model.requestConfirm(id: "test-\(confirms)", summary: "发送邮件给张三", countdown: 5)
            }
            if Date() > deadline || FileManager.default.fileExists(atPath: out.appendingPathComponent("quit").path) {
                remote.on = false
                state.session?.close()
                state.brain.stop()
                UserDefaults.standard.removePersistentDomain(forName: suite)
                exit(0)
            }
        }
        withExtendedLifetime(timer) { app.run() }
    }

    static func append(_ text: String, to url: URL) {
        let data = Data(text.utf8)
        if let h = try? FileHandle(forWritingTo: url) {
            h.seekToEndOfFile()
            h.write(data)
            try? h.close()
        } else {
            try? data.write(to: url)
        }
    }
}

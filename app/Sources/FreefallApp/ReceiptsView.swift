import AppKit
import FreefallCore
import SwiftUI

/// 运行回执: the receipts the brain wrote (src/freefall/receipts.py), read
/// with `receipts --json`. Everything stays on this Mac.
final class ReceiptsModel: ObservableObject {
    static let shared = ReceiptsModel()
    @Published private(set) var receipts: [Receipts.Receipt] = []
    @Published private(set) var loaded = false
    private var working = false
    private var again = false

    /// The newest receipt without typed text or pictures (the phone page).
    var brief: Receipts.Brief? { receipts.first.map(Receipts.Brief.init) }

    func refresh() {
        guard BrainTool.enabled else { return }
        guard !working else {
            again = true
            return
        }
        working = true
        BrainTool.run(Receipts.listArguments()) { [weak self] out in
            guard let self else { return }
            self.working = false
            if let got = out.flatMap(Receipts.parse), got.ok {
                self.receipts = got.receipts
                self.loaded = true
            }
            if self.again {
                self.again = false
                self.refresh()
            }
        }
    }

    /// A task just ended: its receipt is written a moment later.
    func refreshSoon() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in self?.refresh() }
    }
}

/// The 回执 window: receipts newest first, one in detail. 780 x 520.
struct ReceiptsView: View {
    @ObservedObject var model = ReceiptsModel.shared
    @State private var selection: String?

    var shown: Receipts.Receipt? { model.receipts.first { $0.id == selection } ?? model.receipts.first }

    var body: some View {
        NavigationSplitView {
            List(selection: $selection) {
                ForEach(model.receipts) { r in
                    VStack(alignment: .leading, spacing: 1) {
                        Text(r.request).font(T.body).lineLimit(1)
                        Text("\(Self.when(r)) · \(r.statusTitle)").font(T.caption).foregroundStyle(P.ink3)
                    }
                    .frame(height: 34)
                    .tag(r.id)
                }
            }
            .navigationSplitViewColumnWidth(230)
        } detail: {
            if let r = shown {
                detail(r)
            } else {
                Text(model.loaded ? "还没有回执。每个任务结束后会在这里留一张。" : "正在读取回执…")
                    .font(T.body).foregroundStyle(P.ink2)
            }
        }
        .tint(P.canopy)
        .frame(width: 780, height: 520)
        .onAppear { model.refresh() }
    }

    static func when(_ r: Receipts.Receipt) -> String {
        guard let d = r.started else { return r.started_at }
        return d.formatted(date: .abbreviated, time: .shortened)
    }

    func detail(_ r: Receipts.Receipt) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text(r.request).font(T.label).foregroundStyle(P.ink).textSelection(.enabled)
                Text("\(r.statusTitle) · 用时 \(formatDuration(r.duration_s)) · 模型 \(r.model.isEmpty ? "未知" : r.model) · \(Self.when(r))")
                    .font(T.callout).foregroundStyle(P.ink2)
                if !r.summary.isEmpty { Text(r.summary).font(T.body).foregroundStyle(P.ink).textSelection(.enabled) }
                if !r.refused.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("没有执行或只起草的步骤").font(T.caption).foregroundStyle(P.ink3)
                        ForEach(Array(r.refused.enumerated()), id: \.offset) { _, line in
                            Text(line).font(T.callout).foregroundStyle(.orange).textSelection(.enabled)
                        }
                    }
                }
                if !r.start_shot.isEmpty || !r.end_shot.isEmpty {
                    HStack(alignment: .top, spacing: 10) {
                        shot("开始时", r.start_shot)
                        shot("结束时", r.end_shot)
                    }
                    Text("截图只保存在这台 Mac 上。").font(T.caption).foregroundStyle(P.ink3)
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text("做了什么（\(r.steps.count) 步）").font(T.caption).foregroundStyle(P.ink3)
                    ForEach(r.steps) { s in
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text("\(s.n)").font(T.mono.monospacedDigit()).foregroundStyle(P.ink3).frame(width: 22, alignment: .trailing)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(s.line).font(T.mono).lineLimit(2).textSelection(.enabled)
                                Text([s.app, s.resultTitle, s.detail].filter { !$0.isEmpty }.joined(separator: " · "))
                                    .font(T.caption).foregroundStyle(s.refused || s.result == "error" ? Color.orange : P.ink3)
                            }
                        }
                    }
                }
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder func shot(_ title: String, _ path: String) -> some View {
        if !path.isEmpty, let image = NSImage(contentsOfFile: path) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(T.caption).foregroundStyle(P.ink3)
                Image(nsImage: image).resizable().aspectRatio(contentMode: .fit).frame(maxWidth: 250, maxHeight: 160)
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                    .onTapGesture { NSWorkspace.shared.open(URL(fileURLWithPath: path)) }
                    .accessibilityLabel("\(title)的截图")
            }
        }
    }
}

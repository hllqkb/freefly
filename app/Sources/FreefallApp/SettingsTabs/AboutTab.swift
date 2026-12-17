import FreefallClient
import FreefallCore
import SwiftUI

/// Settings > 关于: the version, help when something is wrong, and credits.
struct AboutTab: View {
    @ObservedObject var state: AppState
    @ViewState var reportNote: String?

    var body: some View {
        Form {
            version
            trouble
            credits
        }
    }

    var version: some View {
        Section {
            HStack(spacing: 14) {
                DropMark(size: 40)
                VStack(alignment: .leading, spacing: 3) {
                    Text("自由飞 Freefly").font(T.title).foregroundStyle(P.ink)
                    Text("版本 \(Freefall.version)。开源，支持多种模型。").font(T.callout).foregroundStyle(P.ink2)
                }
            }
            .padding(.vertical, 6)
        }
    }

    var trouble: some View {
        Section {
            LabeledContent {
                HStack {
                    if let reportNote { Text(reportNote).font(T.caption).foregroundStyle(P.ink2) }
                    Button("复制诊断报告") { reportNote = state.pasteboard.write(state.diagnosticReport()) ? "已复制" : "无法复制" }
                }
            } label: {
                SettingLabel("诊断报告", help: "反馈问题时把它贴给我们。")
            }
        } header: {
            FormHeader("遇到问题？")
        } footer: {
            FormFooter(DiagnosticReport.contents)
        }
    }

    var credits: some View {
        Section {
            creditRow("Freefall", what: "电脑操作智能体（macOS App 和 Python 大脑）", url: "https://github.com/walidboulanouar/freefall")
            creditRow("VoiceBridge", what: "手机遥控", url: "https://github.com/diegoyleowu/VoiceBridge")
        } header: {
            FormHeader("开源致谢")
        } footer: {
            FormFooter("Freefly 基于以上两个 MIT 许可的开源项目，许可声明随 App 一并保留。Freefly 是独立项目，与它们的作者没有隶属或背书关系。")
        }
    }

    func creditRow(_ name: String, what: String, url: String) -> some View {
        LabeledContent {
            if let link = URL(string: url) {
                Link("查看项目", destination: link).font(T.callout)
            }
        } label: {
            SettingLabel(name, help: what)
        }
    }
}

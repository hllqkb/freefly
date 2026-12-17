import FreefallClient
import FreefallCore
import SwiftUI

/// Settings: a sidebar of tabs, each tab its own view in SettingsTabs/.
/// To add a setting, add a Section to the tab it belongs to; to add a tab,
/// add a case here and a view there.
struct SettingsView: View {
    enum Pane: String, CaseIterable, Identifiable {
        case general = "General", models = "Models", voice = "Voice", phone = "Phone", safety = "Safety"
        case memory = "Memory", routines = "Routines", shortcuts = "Shortcuts", about = "About"
        var id: String { rawValue }
        var title: String {
            switch self {
            case .general: return "通用"
            case .models: return "模型"
            case .voice: return "语音"
            case .phone: return "手机遥控"
            case .safety: return "安全与隐私"
            case .memory: return "记忆与指令"
            case .routines: return "定时任务"
            case .shortcuts: return "快捷键"
            case .about: return "关于"
            }
        }
        /// One line under the tab's title: what lives here.
        var subtitle: String {
            switch self {
            case .general: return "启动、操作方式、小助手和屏幕标注"
            case .models: return "选择替你干活的模型，保存它的密钥"
            case .voice: return "麦克风、语音识别和朗读回答"
            case .phone: return "扫码后用手机发任务、看进度、确认和停止"
            case .safety: return "操作前的确认、发出的数据和系统权限"
            case .memory: return "它记住的事，以及你给各个 App 定的规矩"
            case .routines: return "把做成过的任务存下来，到点自己再做一遍"
            case .shortcuts: return "说话、打开命令框和停止"
            case .about: return "版本、问题反馈和开源致谢"
            }
        }
        var icon: (String, Color) {
            switch self {
            case .general: return ("gearshape.fill", P.ink2)
            case .models: return ("cpu", P.sky)
            case .voice: return ("mic.fill", P.canopy)
            case .phone: return ("iphone", P.canopy)
            case .safety: return ("lock.shield.fill", P.hold)
            case .memory: return ("brain.head.profile", P.landed)
            case .routines: return ("clock.fill", P.sky)
            case .shortcuts: return ("command", P.ink2)
            case .about: return ("info.circle.fill", P.ink2)
            }
        }
    }

    /// The window's size; `--render-ui` also draws a tall one to show a whole tab.
    static var size = CGSize(width: 780, height: 580)

    @ObservedObject var state: AppState
    @ViewState var pane: Pane?
    /// Shared by 安全与隐私 (what is sent) and 记忆与指令 (the editor).
    @StateObject var appNotes = AppNotesModel()

    init(state: AppState, pane: Pane = .general) {
        self.state = state
        _pane = ViewState(initialValue: pane)
    }

    var body: some View {
        NavigationSplitView {
            List(Pane.allCases, selection: $pane) { p in
                Label {
                    Text(p.title).font(T.body)
                } icon: {
                    Image(systemName: p.icon.0).font(.system(size: 11, weight: .semibold)).foregroundStyle(.white)
                        .frame(width: 22, height: 22)
                        .background(RoundedRectangle(cornerRadius: 6).fill(p.icon.1))
                }
                .padding(.vertical, 2)
                .tag(p)
            }
            .navigationSplitViewColumnWidth(180)
        } detail: {
            let shown = pane ?? .general
            Group {
                switch shown {
                case .general: GeneralTab(state: state)
                case .models: ModelsTab(state: state)
                case .voice: VoiceTab(state: state)
                case .phone: PhoneTab(state: state)
                case .safety: SafetyTab(state: state, appNotes: appNotes)
                case .memory: MemoryTab(state: state, appNotes: appNotes)
                case .routines: RoutinesTab(state: state)
                case .shortcuts: ShortcutsTab(state: state)
                case .about: AboutTab(state: state)
                }
            }
            .formStyle(.grouped)
            .toggleStyle(CanopySwitch())
            .safeAreaInset(edge: .top, spacing: 0) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(shown.title).font(T.title).foregroundStyle(P.ink)
                    Text(shown.subtitle).font(T.callout).foregroundStyle(P.ink2)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 22).padding(.top, 16).padding(.bottom, 4)
            }
        }
        .tint(P.canopy)
        .frame(width: Self.size.width, height: Self.size.height)
    }

    /// Running apps for the Private mode picker, keeping the saved one listed.
    static func appChoices(_ saved: String) -> [String] {
        var apps = AppState.shareableApps()
        if !saved.isEmpty, !apps.contains(saved) { apps.insert(saved, at: 0) }
        return apps
    }
}

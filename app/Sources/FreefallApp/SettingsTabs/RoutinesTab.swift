import FreefallClient
import FreefallCore
import SwiftUI

/// Settings > 定时任务: the routines saved from History, and when each one
/// runs on its own. The brain does the due check (upstream Freefall #140);
/// this tab edits `~/.freefly/routines.json` and re-sends it on every change.
struct RoutinesTab: View {
    @ObservedObject var state: AppState
    /// The routine Delete is about to remove (asks first).
    @ViewState var deleting: String?

    /// Python weekday numbers, as the brain reads them: Monday 0 ... Sunday 6.
    static let dayNames = ["一", "二", "三", "四", "五", "六", "日"]
    static let workdays = [0, 1, 2, 3, 4]

    var body: some View {
        Form {
            if state.routineStore.contents.routines.isEmpty {
                Section {
                    HelpText("还没有例行任务。", color: P.ink3)
                } footer: {
                    FormFooter("怎么存：在隐私模式下共享一个 App，让 Freefly 做成一件事，然后打开“历史记录”，在那次任务下面点“存为例行任务”。")
                }
            }
            ForEach(state.routineStore.contents.routines, id: \.name) { routine in
                section(routine)
            }
            Section(header: FormHeader("到点能运行的条件")) {
                HelpText("Freefly 开着，这台 Mac 没有睡眠也没有锁屏，并且正处于隐私模式、共享着这个任务的目标 App。错过的不会补跑，会告诉你。")
                HelpText("没人盯着时更保守：遇到需要确认的操作，15 秒内没有人同意就当作拒绝。开了手机通知的话，结果、卡住和等待确认都会推到手机。")
            }
        }
        .confirmationDialog(
            "删除例行任务“\(deleting ?? "")”？",
            isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
            titleVisibility: .visible
        ) {
            Button("删除", role: .destructive) {
                if let name = deleting { state.deleteRoutine(name) }
                deleting = nil
            }
            Button("取消", role: .cancel) { deleting = nil }
        } message: {
            Text("它的定时也会一起删除。")
        }
    }

    func section(_ routine: NamedRoutine) -> some View {
        let schedule = state.routineStore.schedule(for: routine.name)
        return Section {
            LabeledContent {
                Text("\(routine.plan.target) · \(routine.plan.steps.count) 步").font(T.callout).foregroundStyle(P.ink2)
            } label: {
                SettingLabel("目标 App", help: routine.plan.request)
            }
            Toggle(isOn: Binding(
                get: { schedule != nil },
                set: { on in
                    state.setSchedule(on ? RoutineSchedule(routine: routine.name, time: "09:00", days: Self.workdays,
                                                           firstRunDryRun: true) : nil,
                                      routine: routine.name)
                }
            )) {
                SettingLabel("定时运行", help: "到点自己做一遍，不用你在电脑前。")
            }
            if let schedule {
                DatePicker(selection: Binding(
                    get: { Self.date(schedule.time) },
                    set: { d in
                        var s = schedule
                        s.time = Self.hhmm(d)
                        state.setSchedule(s, routine: routine.name)
                    }
                ), displayedComponents: .hourAndMinute) {
                    SettingLabel("时间", help: "这台 Mac 的本地时间。")
                }
                LabeledContent {
                    HStack(spacing: 4) {
                        ForEach(0..<7, id: \.self) { day in dayButton(day, schedule, routine.name) }
                    }
                } label: {
                    SettingLabel("星期")
                }
                Toggle(isOn: Binding(
                    get: { schedule.paused == true },
                    set: { paused in
                        var s = schedule
                        s.paused = paused
                        state.setSchedule(s, routine: routine.name)
                    }
                )) {
                    SettingLabel("暂停", help: "暂停期间不会运行，也不会提示错过。")
                }
                if schedule.first_run_dry_run != false {
                    LabeledContent {
                        Button("允许正式执行") { state.allowRealRuns(routine: routine.name) }
                    } label: {
                        SettingLabel("目前只演练",
                                     help: "到点只列出要做的步骤，不动鼠标和键盘。在“历史记录”里看过演练结果没问题，再允许它正式执行。")
                    }
                }
            }
            HStack(spacing: 12) {
                Button("立即运行") { state.ask("run \(routine.name)") }
                    .help("现在就做一遍。需要处于隐私模式并共享 \(routine.plan.target)。")
                Button("删除", role: .destructive) { deleting = routine.name }
            }
        } header: {
            FormHeader(routine.name)
        } footer: {
            if let schedule { FormFooter(Self.summary(schedule)) }
        }
    }

    func dayButton(_ day: Int, _ schedule: RoutineSchedule, _ routine: String) -> some View {
        let on = schedule.days.contains(day)
        return Button {
            var s = schedule
            s.days = on ? s.days.filter { $0 != day } : (s.days + [day]).sorted()
            // The brain refuses a schedule with no day: the last one stays on.
            if !s.days.isEmpty { state.setSchedule(s, routine: routine) }
        } label: {
            Text(Self.dayNames[day]).font(T.callout)
                .foregroundStyle(on ? Color.white : P.ink2)
                .frame(width: 26, height: 22)
                .background(RoundedRectangle(cornerRadius: 6).fill(on ? P.canopy : P.surfaceSunken))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("星期\(Self.dayNames[day])")
        .accessibilityValue(on ? "已选" : "未选")
    }

    /// "每个工作日 09:00，目前只演练" and the like.
    static func summary(_ s: RoutineSchedule) -> String {
        let days = s.days.sorted()
        let which: String
        if days == Array(0..<7) {
            which = "每天"
        } else if days == workdays {
            which = "每个工作日"
        } else {
            which = "每周" + days.filter { dayNames.indices.contains($0) }.map { dayNames[$0] }.joined(separator: "、")
        }
        if s.paused == true { return "\(which) \(s.time)，已暂停" }
        return "\(which) \(s.time)" + (s.first_run_dry_run != false ? "，目前只演练" : "，正式执行")
    }

    static func date(_ hhmm: String) -> Date {
        let parts = hhmm.split(separator: ":").compactMap { Int($0) }
        let h = parts.count == 2 ? parts[0] : 9, m = parts.count == 2 ? parts[1] : 0
        return Calendar.current.date(bySettingHour: h, minute: m, second: 0, of: Date()) ?? Date()
    }

    static func hhmm(_ date: Date) -> String {
        let c = Calendar.current.dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", c.hour ?? 9, c.minute ?? 0)
    }
}

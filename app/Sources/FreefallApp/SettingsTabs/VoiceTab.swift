import FreefallClient
import FreefallCore
import SwiftUI

/// Settings > 语音: the microphone, how speech becomes text, and reading answers aloud.
struct VoiceTab: View {
    @ObservedObject var state: AppState
    @ViewState var microphoneList: [AudioInputDevice] = []

    var body: some View {
        Form {
            microphone
            speechToText
            SpeechRecognitionSection(state: state)
            readAloud
        }
        .onAppear { microphoneList = state.microphones.inputDevices() }
    }

    var microphone: some View {
        Section {
            Picker(selection: Binding(get: { state.companion.microphoneUID ?? "" },
                                      set: { state.companion.microphoneUID = $0.isEmpty ? nil : $0 })) {
                Text("系统默认").tag("")
                ForEach(microphoneList) { Text($0.name).tag($0.uid) }
                if let uid = state.companion.microphoneUID, MicrophoneChoice.resolve(uid: uid, in: microphoneList) == nil {
                    Text("未连接（使用系统默认设备）").tag(uid)
                }
            } label: {
                SettingLabel("麦克风")
            }
            LabeledContent {
                Text("24 kHz 单声道，每段 40 毫秒").font(T.mono).foregroundStyle(P.ink2)
            } label: {
                SettingLabel("格式")
            }
        } header: {
            FormHeader("麦克风")
        } footer: {
            FormFooter("按住说话快捷键时会打开麦克风。实时模式下麦克风保持开启。拔出所选麦克风后会改用系统默认设备。")
        }
    }

    var speechToText: some View {
        Section(header: FormHeader("语音转文字")) {
            Toggle(isOn: Binding(get: { state.voiceLocal }, set: { on in state.setVoiceLocal(on) })) {
                VStack(alignment: .leading, spacing: 3) {
                    SettingLabel("在本机处理语音",
                                 help: "这台 Mac 上的 Whisper 服务（\(BrainLaunch.Voice.localURL)）会将语音转成文字，语音不会发送到云端。请求文字仍会发送给所选模型。启用后，实时模式将关闭，因为实时模式需要向模型传输语音。")
                    if let m = LocalSpeechModel.named(state.speechModel) {
                        // The model wins over this switch, so off here does not mean Live can start.
                        HelpText("下方的“语音识别”已选用 \(m.name)。只要使用这个模型，即使关闭此开关，实时模式也会保持关闭。")
                    }
                }
            }
            Picker(selection: Binding(get: { state.voiceLanguage }, set: { code in
                state.voiceLanguage = code
                state.brainSettingsChanged()
            })) {
                ForEach(BrainLaunch.Voice.languages, id: \.code) { Text($0.name).tag($0.code) }
            } label: {
                SettingLabel("语言", help: "选择你说的语言，供语音识别和模型理解请求时使用。仅适用于 Freefly 启动的大脑进程。")
            }
        }
    }

    var readAloud: some View {
        Section {
            Toggle(isOn: $state.voiceOn) {
                SettingLabel("朗读回答", help: "默认关闭。回答始终显示在屏幕上，开启后还会朗读出来。")
            }
            Group {
                Picker(selection: $state.voiceEngine) {
                    Text("在这台 Mac 上").tag(SpeechSettings.Engine.system)
                    Text("OpenAI（云端）").tag(SpeechSettings.Engine.openai)
                } label: {
                    SettingLabel("语音引擎")
                }
                .onChange(of: state.voiceEngine) { _, _ in state.voiceName = "" }
                Picker(selection: $state.voiceName) {
                    Text("默认").tag("")
                    if state.voiceEngine == .system {
                        ForEach(SystemSpeech.voices, id: \.id) { v in Text(v.name).tag(v.id) }
                    } else {
                        ForEach(SpeechSettings.cloudVoices, id: \.self) { Text($0.capitalized).tag($0) }
                    }
                } label: {
                    SettingLabel("声音")
                }
                LabeledContent {
                    LabeledSlider(value: $state.voiceRate, low: "慢", high: "快", accessibilityLabel: "朗读速度")
                } label: {
                    SettingLabel("语速")
                }
                LabeledContent {
                    Button("试听回答") { state.playTestReply() }
                        .accessibilityHint("用所选声音朗读一句示例，无需麦克风。")
                } label: {
                    SettingLabel("试听")
                }
            }
            .disabled(!state.voiceOn)
        } header: {
            FormHeader("朗读回答")
        } footer: {
            FormFooter(state.voiceEngine == .system
                     ? "在本机朗读，无需密钥，文字不会离开电脑。按说话快捷键或 Esc 可立即停止。"
                     : (KeychainStore.has(account: "OPENAI_API_KEY")
                        ? "每条回答的文字会使用你的密钥发送给 OpenAI，并边接收边播放。按说话快捷键或 Esc 可立即停止。"
                        : "请先在“设置”>“模型”中添加 OpenAI 密钥。此前会在本机朗读。"))
        }
    }
}

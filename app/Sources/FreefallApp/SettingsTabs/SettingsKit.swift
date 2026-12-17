import FreefallClient
import SwiftUI

/// Shared pieces of the Settings tabs, so every row reads the same way:
/// a title, the helper text under it, the control on the right.

/// Helper text under a control or at the end of a section.
struct HelpText: View {
    let text: String
    var color: Color = P.ink2
    init(_ text: String, color: Color = P.ink2) {
        self.text = text
        self.color = color
    }
    var body: some View {
        Text(text).font(T.callout).foregroundStyle(color)
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// A row's title with its helper text under it: the label of a toggle,
/// stepper or picker row.
struct SettingLabel: View {
    let title: String
    var help: String?
    init(_ title: String, help: String? = nil) {
        self.title = title
        self.help = help
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(T.body).foregroundStyle(P.ink)
            if let help {
                Text(help).font(T.callout).foregroundStyle(P.ink2).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.vertical, 1)
    }
}

/// "slow [slider] fast": a slider with a word at each end.
struct LabeledSlider: View {
    @Binding var value: Double
    let low: String
    let high: String
    var step: Double?
    let accessibilityLabel: String
    var body: some View {
        HStack(spacing: 8) {
            Text(low).font(T.caption).foregroundStyle(P.ink3)
            Group {
                if let step {
                    Slider(value: $value, in: 0...1, step: step)
                } else {
                    Slider(value: $value, in: 0...1)
                }
            }
            .frame(width: 150)
            .accessibilityLabel(accessibilityLabel)
            Text(high).font(T.caption).foregroundStyle(P.ink3)
        }
    }
}

/// Helper text under a whole section, lined up with the section's header.
struct FormFooter: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View { HelpText(text).padding(.horizontal, 10) }
}

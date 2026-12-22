import SwiftUI

struct SettingGroup<Content: View>: View {
    @ViewBuilder var content: () -> Content
    var body: some View {
        VStack(alignment: .leading, spacing: 0, content: content)
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.background.opacity(0.68), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).stroke(.primary.opacity(0.085)))
    }
}

struct SettingRow<Control: View>: View {
    let title: String
    let detail: String?
    @ViewBuilder let control: () -> Control

    init(_ title: String, _ detail: String? = nil, @ViewBuilder control: @escaping () -> Control) {
        self.title = title
        self.detail = detail
        self.control = control
    }

    var body: some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.body)
                if let detail { Hint(detail) }
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            control().fixedSize()
        }
        .padding(.vertical, 14)
        .frame(minHeight: 52)
    }
}

struct Hint: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text)
            .font(.system(size: 12))
            .foregroundStyle(.secondary)
            .lineSpacing(3)
            .fixedSize(horizontal: false, vertical: true)
    }
}

struct SwitchControl: View {
    let label: String
    let value: Bool
    let change: (Bool) -> Void

    init(_ label: String, _ value: Bool, change: @escaping (Bool) -> Void) {
        self.label = label
        self.value = value
        self.change = change
    }

    var body: some View {
        Toggle(label, isOn: Binding(get: { value }, set: change))
            .labelsHidden()
            .controlSize(.small)
    }
}

struct Keycaps: View {
    let shortcut: DesktopShortcut
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let compact = shortcut.label.count > 3
        HStack(spacing: 5) {
            ForEach(Array(shortcut.label.enumerated()), id: \.offset) { _, character in
                let command = character == "⌘" && !compact
                ZStack {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Color.primary.opacity(scheme == .dark ? 0.17 : 0.21)).offset(y: 2)
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Color(nsColor: .controlBackgroundColor).gradient)
                        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).stroke(.primary.opacity(0.13)))
                    if command {
                        VStack(alignment: .trailing, spacing: 3) {
                            Text("⌘").font(.system(size: 17, weight: .medium))
                            Text("command").font(.system(size: 9, weight: .medium))
                        }
                        .padding(.trailing, 6).frame(maxWidth: .infinity, alignment: .trailing)
                    } else {
                        Text(String(character)).font(.system(size: compact ? 15 : 19, weight: .medium))
                    }
                }
                .foregroundStyle(.primary.opacity(0.82))
                .frame(width: compact ? 31 : command ? 62 : 45, height: compact ? 34 : 45)
                .shadow(color: .black.opacity(0.05), radius: 2, y: 2)
            }
        }
        .accessibilityElement(children: .ignore).accessibilityLabel(shortcut.label)
    }
}

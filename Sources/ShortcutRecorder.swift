import Carbon.HIToolbox
import SwiftUI

struct ShortcutRecorder: View {
    let current: DesktopShortcut
    let onChange: (DesktopShortcut) -> Void
    let onRecording: (Bool) -> Void
    @State private var recording = false
    @State private var invalid = false
    @State private var selection: DesktopShortcut?

    var body: some View {
        Button(bilingual("录制…", "Record…")) {
            invalid = false
            selection = nil
            recording = true
        }
        .accessibilityLabel(bilingual("录制桌面快捷键", "Record desktop shortcut"))
        .sheet(isPresented: $recording, onDismiss: {
            // Restore the previous registration before attempting the replacement.
            onRecording(false)
            if let selection, selection != current { onChange(selection) }
        }) {
            VStack(spacing: 12) {
                Text(bilingual("按下新的快捷键", "Press your new shortcut"))
                    .font(.headline)
                Text(bilingual("用 ⌘、⌥ 或 ⌃ 搭配字母或数字。", "Use ⌘, ⌥ or ⌃ with a letter or number."))
                Text(invalid ? bilingual("这个组合不可用，请换一组。", "Try a different combination.")
                             : bilingual("当前快捷键  ", "Current shortcut  ") + current.label)
                    .foregroundStyle(invalid ? Color.red : Color.secondary)
                    .font(.callout)
                Button(bilingual("取消", "Cancel")) { recording = false }
                    .keyboardShortcut(.cancelAction)
            }
            .fixedSize()
            .padding(24)
            .background(RecordingSurface { shortcut in
                if let shortcut {
                    selection = shortcut
                    recording = false
                } else {
                    invalid = true
                }
            } cancel: { recording = false })
            .onAppear { onRecording(true) }
        }
    }
}

/// Only the recording sheet receives events. Nothing is installed system-wide.
private struct RecordingSurface: NSViewRepresentable {
    let receive: (DesktopShortcut?) -> Void
    let cancel: () -> Void

    func makeNSView(context: Context) -> Surface { Surface(frame: .zero) }
    func updateNSView(_ view: Surface, context: Context) {
        view.receive = receive
        view.cancel = cancel
    }

    static func dismantleNSView(_ view: Surface, coordinator: ()) {
        view.stop()
    }

    final class Surface: NSView {
        var receive: ((DesktopShortcut?) -> Void)?
        var cancel: (() -> Void)?
        private var monitor: Any?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            stop()
            guard let window else { return }
            NotificationCenter.default.addObserver(self, selector: #selector(lostFocus),
                name: NSWindow.didResignKeyNotification, object: window)
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard let self, let sheet = self.window, sheet.isKeyWindow,
                      event.window === sheet else { return event }
                guard !event.isARepeat else { return nil }
                if event.keyCode == kVK_Escape {
                    self.lostFocus()
                    return nil
                }
                let keys = event.modifierFlags
                var flags = 0
                if keys.contains(.command) { flags |= cmdKey }
                if keys.contains(.control) { flags |= controlKey }
                if keys.contains(.option) { flags |= optionKey }
                if keys.contains(.shift) { flags |= shiftKey }
                let choice = keys.contains(.function) ? nil
                    : DesktopShortcut(keyCode: UInt32(event.keyCode), modifiers: UInt32(flags))
                if choice != nil { self.stop() }
                self.receive?(choice)
                return nil
            }
        }

        @objc private func lostFocus() {
            stop()
            cancel?()
        }

        func stop() {
            NotificationCenter.default.removeObserver(self, name: NSWindow.didResignKeyNotification, object: nil)
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
        }
    }
}

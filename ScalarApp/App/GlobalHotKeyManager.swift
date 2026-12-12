import AppKit
import Carbon
import SwiftUI

/// Manages a system-wide global hotkey via Carbon `RegisterEventHotKey`.
/// Works cleanly over full-screen apps and while Scalar is in accessory (`LSUIElement`) mode.
@MainActor
final class GlobalHotKeyManager {
    private var hotKeyRef: EventHotKeyRef?
    private var eventHandlerRef: EventHandlerRef?
    /// `false` when the last registration failed, e.g. because another app already owns the combination.
    private(set) var isRegistered: Bool = false
    private let onTrigger: @MainActor () -> Void

    private static let signature: OSType = 0x53434C52 // 'SCLR'
    private static let hotKeyID: UInt32 = 1

    /// Default hotkey: Option + Space (keyCode 49, optionKey).
    static let defaultKeyCode: UInt32 = UInt32(kVK_Space)
    static let defaultModifiers: UInt32 = UInt32(optionKey)

    static let pauseRecordingNotification = Notification.Name("ScalarHotKeyPauseForRecording")
    static let resumeRecordingNotification = Notification.Name("ScalarHotKeyResumeAfterRecording")

    private var savedRegistration: (keyCode: UInt32, carbonModifiers: UInt32)?
    private var pauseObserver: NSObjectProtocol?
    private var resumeObserver: NSObjectProtocol?

    init(onTrigger: @escaping @MainActor () -> Void) {
        self.onTrigger = onTrigger
        installEventHandler()
        pauseObserver = NotificationCenter.default.addObserver(
            forName: Self.pauseRecordingNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.isRegistered else { return }
                self.unregister()
            }
        }
        resumeObserver = NotificationCenter.default.addObserver(
            forName: Self.resumeRecordingNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, !self.isRegistered, let saved = self.savedRegistration else { return }
                self.register(keyCode: saved.keyCode, carbonModifiers: saved.carbonModifiers)
            }
        }
    }

    deinit {
        if let pauseObserver { NotificationCenter.default.removeObserver(pauseObserver) }
        if let resumeObserver { NotificationCenter.default.removeObserver(resumeObserver) }
        if let hotKeyRef {
            UnregisterEventHotKey(hotKeyRef)
        }
        if let eventHandlerRef {
            RemoveEventHandler(eventHandlerRef)
        }
    }

    func register(keyCode: UInt32, carbonModifiers: UInt32) {
        unregister()
        savedRegistration = (keyCode, carbonModifiers)

        let eventHotKeyID = EventHotKeyID(
            signature: Self.signature,
            id: Self.hotKeyID
        )
        var ref: EventHotKeyRef?
        let status = RegisterEventHotKey(
            keyCode,
            carbonModifiers,
            eventHotKeyID,
            GetApplicationEventTarget(),
            0,
            &ref
        )
        if status == noErr {
            hotKeyRef = ref
        }
        isRegistered = (status == noErr)
    }

    func unregister() {
        if let hotKeyRef {
            UnregisterEventHotKey(hotKeyRef)
            self.hotKeyRef = nil
        }
        isRegistered = false
    }

    private func installEventHandler() {
        var eventSpec = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )

        let selfPtr = Unmanaged.passUnretained(self).toOpaque()
        let callback: EventHandlerUPP = { _, event, userData -> OSStatus in
            guard let userData, let event else { return OSStatus(eventNotHandledErr) }
            var hotKeyID = EventHotKeyID()
            let err = GetEventParameter(
                event,
                EventParamName(kEventParamDirectObject),
                EventParamType(typeEventHotKeyID),
                nil,
                MemoryLayout<EventHotKeyID>.size,
                nil,
                &hotKeyID
            )
            guard err == noErr,
                  hotKeyID.signature == GlobalHotKeyManager.signature,
                  hotKeyID.id == GlobalHotKeyManager.hotKeyID
            else {
                return OSStatus(eventNotHandledErr)
            }

            let manager = Unmanaged<GlobalHotKeyManager>.fromOpaque(userData).takeUnretainedValue()
            Task { @MainActor in
                manager.onTrigger()
            }
            return noErr
        }

        InstallEventHandler(
            GetApplicationEventTarget(),
            callback,
            1,
            &eventSpec,
            selfPtr,
            &eventHandlerRef
        )
    }
}

// MARK: - Formatting & Conversion Helpers

enum HotKeyFormatter {
    static func carbonModifiers(from flags: NSEvent.ModifierFlags) -> UInt32 {
        var mods: UInt32 = 0
        if flags.contains(.command) { mods |= UInt32(cmdKey) }
        if flags.contains(.option) { mods |= UInt32(optionKey) }
        if flags.contains(.control) { mods |= UInt32(controlKey) }
        if flags.contains(.shift) { mods |= UInt32(shiftKey) }
        return mods
    }

    static func displayString(keyCode: UInt32, carbonModifiers: UInt32) -> String {
        var parts: [String] = []
        if (carbonModifiers & UInt32(controlKey)) != 0 { parts.append("⌃") }
        if (carbonModifiers & UInt32(optionKey)) != 0 { parts.append("⌥") }
        if (carbonModifiers & UInt32(shiftKey)) != 0 { parts.append("⇧") }
        if (carbonModifiers & UInt32(cmdKey)) != 0 { parts.append("⌘") }
        parts.append(keyName(for: keyCode))
        return parts.joined()
    }

    static func keyName(for keyCode: UInt32) -> String {
        switch Int(keyCode) {
        case kVK_Space: return "Space"
        case kVK_Return: return "↩"
        case kVK_Tab: return "⇥"
        case kVK_Escape: return "⎋"
        case kVK_Delete: return "⌫"
        case kVK_ANSI_A: return "A"
        case kVK_ANSI_B: return "B"
        case kVK_ANSI_C: return "C"
        case kVK_ANSI_D: return "D"
        case kVK_ANSI_E: return "E"
        case kVK_ANSI_F: return "F"
        case kVK_ANSI_G: return "G"
        case kVK_ANSI_H: return "H"
        case kVK_ANSI_I: return "I"
        case kVK_ANSI_J: return "J"
        case kVK_ANSI_K: return "K"
        case kVK_ANSI_L: return "L"
        case kVK_ANSI_M: return "M"
        case kVK_ANSI_N: return "N"
        case kVK_ANSI_O: return "O"
        case kVK_ANSI_P: return "P"
        case kVK_ANSI_Q: return "Q"
        case kVK_ANSI_R: return "R"
        case kVK_ANSI_S: return "S"
        case kVK_ANSI_T: return "T"
        case kVK_ANSI_U: return "U"
        case kVK_ANSI_V: return "V"
        case kVK_ANSI_W: return "W"
        case kVK_ANSI_X: return "X"
        case kVK_ANSI_Y: return "Y"
        case kVK_ANSI_Z: return "Z"
        case kVK_ANSI_0: return "0"
        case kVK_ANSI_1: return "1"
        case kVK_ANSI_2: return "2"
        case kVK_ANSI_3: return "3"
        case kVK_ANSI_4: return "4"
        case kVK_ANSI_5: return "5"
        case kVK_ANSI_6: return "6"
        case kVK_ANSI_7: return "7"
        case kVK_ANSI_8: return "8"
        case kVK_ANSI_9: return "9"
        case kVK_ANSI_Equal: return "="
        case kVK_ANSI_Minus: return "-"
        case kVK_ANSI_Slash: return "/"
        case kVK_ANSI_Backslash: return "\\"
        case kVK_ANSI_Grave: return "`"
        case kVK_F1: return "F1"
        case kVK_F2: return "F2"
        case kVK_F3: return "F3"
        case kVK_F4: return "F4"
        case kVK_F5: return "F5"
        case kVK_F6: return "F6"
        case kVK_F7: return "F7"
        case kVK_F8: return "F8"
        case kVK_F9: return "F9"
        case kVK_F10: return "F10"
        case kVK_F11: return "F11"
        case kVK_F12: return "F12"
        default: return "Key \(keyCode)"
        }
    }
}

/// Interactive hotkey recorder pill used in Settings -> General.
struct HotKeyRecorderView: View {
    @Binding var keyCode: UInt32
    @Binding var modifiers: UInt32
    var onChanged: (UInt32, UInt32) -> Void

    @State private var isRecording = false
    @State private var monitor: Any?

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: ScalarRadius.control + 1, style: .continuous)
        let isDefault = keyCode == GlobalHotKeyManager.defaultKeyCode && modifiers == GlobalHotKeyManager.defaultModifiers

        HStack(spacing: ScalarSpace.s) {
            Button {
                toggleRecording()
            } label: {
                HStack(spacing: 6) {
                    if isRecording {
                        ScalarStatusDot(color: Color(nsColor: .systemRed), size: 6)
                        Text("Type a shortcut")
                            .font(.system(size: 12.5))
                            .foregroundStyle(ScalarBrand.inkSecondary)
                    } else {
                        Text(HotKeyFormatter.displayString(keyCode: keyCode, carbonModifiers: modifiers))
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(ScalarBrand.ink)
                    }
                }
                .frame(minWidth: 112)
                .padding(.horizontal, ScalarSpace.s + 2)
                .frame(height: 26)
                .background(shape.fill(ScalarBrand.surface))
                .overlay(
                    shape.strokeBorder(
                        isRecording ? ScalarBrand.accent : ScalarBrand.borderStrong,
                        lineWidth: isRecording ? 1.25 : 0.5
                    )
                )
                .contentShape(shape)
                .animation(.easeOut(duration: 0.15), value: isRecording)
            }
            .buttonStyle(.plain)
            .help(isRecording ? "Press the new shortcut, or Esc to cancel" : "Click to record a new shortcut")
            .accessibilityLabel("Keyboard shortcut")
            .accessibilityValue(isRecording ? "Recording" : HotKeyFormatter.displayString(keyCode: keyCode, carbonModifiers: modifiers))

            if !isDefault {
                Button {
                    stopRecording()
                    keyCode = GlobalHotKeyManager.defaultKeyCode
                    modifiers = GlobalHotKeyManager.defaultModifiers
                    onChanged(keyCode, modifiers)
                } label: {
                    Image(systemName: "arrow.counterclockwise")
                        .font(.system(size: 11, weight: .semibold))
                }
                .buttonStyle(ScalarButtonStyle())
                .help("Use the default shortcut")
                .accessibilityLabel("Use the default shortcut")
            }
        }
        .onDisappear {
            stopRecording()
        }
    }

    private func toggleRecording() {
        if isRecording {
            stopRecording()
        } else {
            startRecording()
        }
    }

    private func startRecording() {
        isRecording = true
        NotificationCenter.default.post(name: GlobalHotKeyManager.pauseRecordingNotification, object: nil)
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if event.keyCode == UInt16(kVK_Escape) {
                stopRecording()
                return nil
            }
            let carbonMods = HotKeyFormatter.carbonModifiers(from: event.modifierFlags)
            // Require at least one modifier key for a global shortcut
            guard carbonMods != 0 else {
                NSSound.beep()
                return nil
            }
            keyCode = UInt32(event.keyCode)
            modifiers = carbonMods
            onChanged(keyCode, modifiers)
            stopRecording()
            return nil
        }
    }

    private func stopRecording() {
        let wasRecording = isRecording
        isRecording = false
        if let monitor {
            NSEvent.removeMonitor(monitor)
            self.monitor = nil
        }
        if wasRecording {
            NotificationCenter.default.post(name: GlobalHotKeyManager.resumeRecordingNotification, object: nil)
        }
    }
}

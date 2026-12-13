import AppKit
import Carbon.HIToolbox

/// A keyboard shortcut that works from any app.
public struct RecordShortcut: Codable, Equatable, Sendable {
    public var keyCode: UInt32
    /// `NSEvent.ModifierFlags` raw value.
    public var modifiers: UInt
    /// The key as shown to the user, e.g. "R" or "F5".
    public var keyLabel: String

    public init(keyCode: UInt32, modifiers: NSEvent.ModifierFlags, keyLabel: String) {
        self.keyCode = keyCode
        self.modifiers = modifiers.intersection([.command, .option, .control, .shift]).rawValue
        self.keyLabel = keyLabel
    }

    public static let standard = RecordShortcut(keyCode: UInt32(kVK_ANSI_R), modifiers: [.option, .command], keyLabel: "R")

    private var flags: NSEvent.ModifierFlags { NSEvent.ModifierFlags(rawValue: modifiers) }

    /// A shortcut needs ⌘, ⌥ or ⌃, so it can't swallow ordinary typing.
    public var isValid: Bool { !flags.intersection([.command, .option, .control]).isEmpty }

    /// In the order macOS shows them: ⌃⌥⇧⌘ then the key.
    public var symbols: [String] {
        var result: [String] = []
        if flags.contains(.control) { result.append("⌃") }
        if flags.contains(.option) { result.append("⌥") }
        if flags.contains(.shift) { result.append("⇧") }
        if flags.contains(.command) { result.append("⌘") }
        return result + [keyLabel]
    }

    public var display: String { symbols.joined() }

    var carbonModifiers: UInt32 {
        var result = 0
        if flags.contains(.command) { result |= cmdKey }
        if flags.contains(.option) { result |= optionKey }
        if flags.contains(.control) { result |= controlKey }
        if flags.contains(.shift) { result |= shiftKey }
        return UInt32(result)
    }
}

/// Registers one global shortcut with the system. Needs no permission.
@MainActor
public final class GlobalHotKey {
    private var reference: EventHotKeyRef?
    private var handlerReference: EventHandlerRef?
    private let action: () -> Void

    public init(action: @escaping () -> Void) {
        self.action = action
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, context in
            let hotKey = Unmanaged<GlobalHotKey>.fromOpaque(context!).takeUnretainedValue()
            MainActor.assumeIsolated { hotKey.action() }
            return noErr
        }, 1, &spec, Unmanaged.passUnretained(self).toOpaque(), &handlerReference)
    }

    /// Returns false if the system refused, usually because another app has the shortcut.
    @discardableResult
    public func register(_ shortcut: RecordShortcut?) -> Bool {
        if let reference { UnregisterEventHotKey(reference) }
        reference = nil
        guard let shortcut, shortcut.isValid else { return shortcut == nil }
        let id = EventHotKeyID(signature: OSType(0x424C_4954), id: 1)   // "BLIT"
        return RegisterEventHotKey(shortcut.keyCode, shortcut.carbonModifiers, id, GetApplicationEventTarget(), 0, &reference) == noErr
    }
}

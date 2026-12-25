import Carbon
import GroveCore

// Register a single shortcut with the system. Never tap the global keyboard stream.
@MainActor
final class PanelHotKey {
    static let letters = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ").map(String.init)
    private static let codes = [
        kVK_ANSI_A, kVK_ANSI_B, kVK_ANSI_C, kVK_ANSI_D, kVK_ANSI_E, kVK_ANSI_F, kVK_ANSI_G,
        kVK_ANSI_H, kVK_ANSI_I, kVK_ANSI_J, kVK_ANSI_K, kVK_ANSI_L, kVK_ANSI_M, kVK_ANSI_N,
        kVK_ANSI_O, kVK_ANSI_P, kVK_ANSI_Q, kVK_ANSI_R, kVK_ANSI_S, kVK_ANSI_T, kVK_ANSI_U,
        kVK_ANSI_V, kVK_ANSI_W, kVK_ANSI_X, kVK_ANSI_Y, kVK_ANSI_Z
    ]
    private var handler: EventHandlerRef?
    private var key: EventHotKeyRef?
    private var serial: UInt32 = 0
    private var active: PanelShortcut?
    private var pressed = false
    var toggle: (() -> Void)?

    private func install() -> Bool {
        if handler != nil { return true }
        var types = [kEventHotKeyPressed, kEventHotKeyReleased].map {
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32($0))
        }
        return InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
            guard let event, let context else { return OSStatus(eventNotHandledErr) }
            var id = EventHotKeyID()
            guard GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                    nil, MemoryLayout<EventHotKeyID>.size, nil, &id) == noErr,
                  id.signature == 0x4D475256 else { return OSStatus(eventNotHandledErr) }
            let owner = Unmanaged<PanelHotKey>.fromOpaque(context).takeUnretainedValue()
            let number = id.id
            let down = GetEventKind(event) == kEventHotKeyPressed
            return MainActor.assumeIsolated {
                guard owner.key != nil, owner.serial == number else { return OSStatus(eventNotHandledErr) }
                let fire = down && !owner.pressed
                owner.pressed = down
                if fire { owner.toggle?() }
                return noErr
            }
        }, 2, &types, Unmanaged.passUnretained(self).toOpaque(), &handler) == noErr
    }

    func register(_ shortcut: PanelShortcut?) -> Bool {
        if shortcut == active { return true }
        guard let shortcut else {
            if let key { UnregisterEventHotKey(key) }
            key = nil
            active = nil
            pressed = false
            return true
        }
        guard let index = Self.letters.firstIndex(of: shortcut.letter), install() else { return false }
        let flags: Int
        switch shortcut.chord {
        case .optionCommand: flags = optionKey | cmdKey
        case .controlOption: flags = controlKey | optionKey
        case .controlCommand: flags = controlKey | cmdKey
        case .shiftCommand: flags = shiftKey | cmdKey
        case .triple: flags = controlKey | optionKey | cmdKey
        }
        var candidate: EventHotKeyRef?
        let id = EventHotKeyID(signature: 0x4D475256, id: serial &+ 1)
        guard RegisterEventHotKey(UInt32(Self.codes[index]), UInt32(flags), id, GetApplicationEventTarget(),
                                  UInt32(kEventHotKeyExclusive), &candidate) == noErr, let candidate else { return false }
        if let key { UnregisterEventHotKey(key) }
        key = candidate
        active = shortcut
        serial = id.id
        pressed = false
        return true
    }

    func stop() {
        _ = register(nil)
        if let handler { RemoveEventHandler(handler) }
        handler = nil
    }
}

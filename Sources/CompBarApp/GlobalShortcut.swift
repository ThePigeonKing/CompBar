import Carbon

@MainActor
final class GlobalShortcut {
    static let displayName = "⌃⌥⌘B"

    private nonisolated static let signature: OSType = 0x434D5042 // CMPB
    private nonisolated static let identifier: UInt32 = 1

    private let action: @MainActor () -> Void
    private var hotKey: EventHotKeyRef?
    private var handler: EventHandlerRef?

    init?(action: @escaping @MainActor () -> Void) {
        self.action = action
        let target = GetApplicationEventTarget()
        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        let handlerStatus = InstallEventHandler(
            target,
            Self.handleEvent,
            1,
            &eventType,
            Unmanaged.passUnretained(self).toOpaque(),
            &handler
        )
        guard handlerStatus == noErr else { return nil }

        let hotKeyID = EventHotKeyID(signature: Self.signature, id: Self.identifier)
        let registerStatus = RegisterEventHotKey(
            UInt32(kVK_ANSI_B), UInt32(controlKey | optionKey | cmdKey),
            hotKeyID, target, OptionBits(kEventHotKeyExclusive), &hotKey
        )
        guard registerStatus == noErr else {
            unregister()
            return nil
        }
    }

    func unregister() {
        if let hotKey {
            UnregisterEventHotKey(hotKey)
            self.hotKey = nil
        }
        if let handler {
            RemoveEventHandler(handler)
            self.handler = nil
        }
    }

    private nonisolated static let handleEvent: EventHandlerUPP = { _, event, userData in
        guard let event, let userData else { return OSStatus(eventNotHandledErr) }
        var hotKeyID = EventHotKeyID()
        let status = GetEventParameter(
            event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
            nil, MemoryLayout<EventHotKeyID>.size, nil, &hotKeyID
        )
        guard status == noErr, hotKeyID.signature == signature, hotKeyID.id == identifier else {
            return OSStatus(eventNotHandledErr)
        }

        let shortcut = Unmanaged<GlobalShortcut>.fromOpaque(userData).takeUnretainedValue()
        Task { @MainActor [weak shortcut] in shortcut?.action() }
        return noErr
    }
}

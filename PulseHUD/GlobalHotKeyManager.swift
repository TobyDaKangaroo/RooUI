#if os(macOS)
import Carbon
import os

/// A system-wide keyboard shortcut, registered through Carbon.
///
/// Carbon hot keys work whichever app has focus and need no Accessibility permission.
/// One event handler serves every shortcut and looks the action up by id, so keep each
/// manager for the life of the app.
final class GlobalHotKeyManager {
    /// False if macOS refused the registration.
    private(set) var isRegistered = false

    private let id: UInt32
    private var hotKey: EventHotKeyRef?

    /// Actions by shortcut id, and the shared handler, installed on first use.
    private static var actions: [UInt32: () -> Void] = [:]
    private static var handlerStatus: OSStatus?

    /// Defaults to Option + Space.
    init(
        keyCode: UInt32 = UInt32(kVK_Space),
        modifiers: UInt32 = UInt32(optionKey),
        id: UInt32 = 1,
        action: @escaping () -> Void
    ) {
        self.id = id
        Self.actions[id] = action
        let installStatus = Self.installHandler()

        let hotKeyID = EventHotKeyID(signature: 0x504C_5348, id: id) // "PLSH"
        let registerStatus = RegisterEventHotKey(
            keyCode, modifiers, hotKeyID, GetApplicationEventTarget(), 0, &hotKey
        )

        isRegistered = installStatus == noErr && registerStatus == noErr
        Logger(subsystem: "PulseHUD", category: "HotKey")
            .notice("Global hot key \(id): install \(installStatus), register \(registerStatus)")
    }

    deinit {
        if let hotKey { UnregisterEventHotKey(hotKey) }
        Self.actions[id] = nil
    }

    private static func installHandler() -> OSStatus {
        if let handlerStatus { return handlerStatus }
        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        let status = InstallEventHandler(
            GetApplicationEventTarget(),
            { _, event, _ in
                guard let event else { return OSStatus(eventNotHandledErr) }
                var pressed = EventHotKeyID()
                let status = GetEventParameter(
                    event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                    nil, MemoryLayout<EventHotKeyID>.size, nil, &pressed
                )
                guard status == noErr else { return OSStatus(eventNotHandledErr) }
                Task { @MainActor in GlobalHotKeyManager.actions[pressed.id]?() }
                return noErr
            },
            1, &eventType, nil, nil
        )
        handlerStatus = status
        return status
    }
}
#endif

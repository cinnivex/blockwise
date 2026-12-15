import Carbon
import Foundation

/// Registers a system-wide keyboard shortcut via Carbon's RegisterEventHotKey.
/// This works without Accessibility permission, unlike CGEvent taps.
@MainActor
final class HotKey {
    private static var registry: [UInt32: HotKey] = [:]
    private static var nextID: UInt32 = 1
    private static var handlerInstalled = false

    private var hotKeyRef: EventHotKeyRef?
    private let id: UInt32
    private let handler: () -> Void

    init(keyCode: Int, modifiers: Int, handler: @escaping () -> Void) {
        self.handler = handler
        id = HotKey.nextID
        HotKey.nextID += 1
        HotKey.registry[id] = self
        HotKey.installHandlerIfNeeded()

        let hkID = EventHotKeyID(signature: OSType(0x424C4B57) /* "BLKW" */, id: id)
        let status = RegisterEventHotKey(UInt32(keyCode), UInt32(modifiers), hkID,
                                         GetApplicationEventTarget(), 0, &hotKeyRef)
        if status != noErr {
            NSLog("BlockwiseBar: RegisterEventHotKey failed (%d) — the shortcut may be taken by another app", status)
        }
    }

    private static func installHandlerIfNeeded() {
        guard !handlerInstalled else { return }
        handlerInstalled = true
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard),
                                 eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ -> OSStatus in
            var hkID = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject),
                              EventParamType(typeEventHotKeyID), nil,
                              MemoryLayout<EventHotKeyID>.size, nil, &hkID)
            let id = hkID.id
            MainActor.assumeIsolated {
                HotKey.registry[id]?.handler()
            }
            return noErr
        }, 1, &spec, nil, nil)
    }

    func unregister() {
        if let ref = hotKeyRef { UnregisterEventHotKey(ref) }
        hotKeyRef = nil
        HotKey.registry[id] = nil
    }
}

import Carbon
import Foundation

/// System-wide hotkeys (they work while the game is in front). Carbon's RegisterEventHotKey needs no
/// Accessibility permission; the key combination is taken by this app while it runs.
final class HotKeys {
    static let shared = HotKeys()
    private var actions: [UInt32: () -> Void] = [:]
    private var refs: [EventHotKeyRef] = []
    private var installed = false

    /// keyCode: a kVK_ constant; modifiers: Carbon flags (optionKey, cmdKey, shiftKey, controlKey).
    func register(keyCode: Int, modifiers: Int, action: @escaping () -> Void) {
        installHandler()
        let id = UInt32(actions.count + 1)
        actions[id] = action
        var ref: EventHotKeyRef?
        let hkID = EventHotKeyID(signature: OSType(0x4D455850), id: id)     // 'MEXP'
        if RegisterEventHotKey(UInt32(keyCode), UInt32(modifiers), hkID, GetApplicationEventTarget(), 0, &ref) == noErr, let ref {
            refs.append(ref)
        }
    }

    private func installHandler() {
        guard !installed else { return }
        installed = true
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var hk = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                              nil, MemoryLayout<EventHotKeyID>.size, nil, &hk)
            HotKeys.shared.actions[hk.id]?()
            return noErr
        }, 1, &spec, nil, nil)
    }
}

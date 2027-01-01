// Adapted from Quiet Pointer's HotKeyManager. MIT, see QuietPointer-MIT.txt.
import Carbon.HIToolbox
import Foundation

final class HotKeys {
    enum Action: UInt32, CaseIterable { case pointer = 1, presentation, presentationAlternate }
    private static let signature: OSType = 0x504B4C54 // PKLT
    private var registered: [Action: (shortcut: Shortcut, cancel: () -> Void, delivery: Delivery)] = [:]
    private var nextID: UInt32 = 0

    // Only the active registration keeps this delivery token alive.
    private final class Delivery {
        let id: UInt32
        init(id: UInt32) { self.id = id }

        func pending(_ fire: @escaping () -> Void) -> () -> Void {
            { [weak self] in
                guard self != nil else { return }
                fire()
            }
        }
    }

    private var handler: EventHandlerRef?
    private var pressed: Set<Action> = []
    var onFire: ((Action) -> Void)?

    typealias Reserve = (Shortcut, EventHotKeyID) -> (() -> Void)?
    private let reserve: Reserve
    private let enqueue: (@escaping () -> Void) -> Void

    init(reserve: @escaping Reserve = HotKeys.reserveSystemShortcut,
         enqueue: @escaping (@escaping () -> Void) -> Void = { DispatchQueue.main.async(execute: $0) }) {
        self.reserve = reserve
        self.enqueue = enqueue
    }

    private static func reserveSystemShortcut(_ shortcut: Shortcut, id: EventHotKeyID) -> (() -> Void)? {
        var reference: EventHotKeyRef?
        let status = RegisterEventHotKey(shortcut.keyCode, shortcut.modifiers, id,
                                         GetApplicationEventTarget(), UInt32(kEventHotKeyExclusive), &reference)
        guard status == noErr, let reference else { return nil }
        return { UnregisterEventHotKey(reference) }
    }

    func contains(_ action: Action) -> Bool { registered[action] != nil }

    @discardableResult
    func register(_ shortcut: Shortcut, for action: Action) -> Bool {
        if registered[action]?.shortcut == shortcut { return true }
        guard installHandler() else { return false }
        nextID &+= 1
        let id = EventHotKeyID(signature: Self.signature, id: nextID)
        guard let cancel = reserve(shortcut, id) else { return false }
        unregister(action)
        registered[action] = (shortcut, cancel, Delivery(id: nextID))
        return true
    }

    func unregister(_ action: Action) {
        pressed.remove(action)
        registered.removeValue(forKey: action)?.cancel()
    }

    func clearPressedKeys() { pressed.removeAll() }

    func stop() {
        Action.allCases.forEach(unregister)
        if let handler { RemoveEventHandler(handler) }
        handler = nil
    }

    private func installHandler() -> Bool {
        if handler != nil { return true }
        let spec = [kEventHotKeyPressed, kEventHotKeyReleased].map {
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32($0))
        }
        let callback: EventHandlerUPP = { _, event, context in
            guard let event, let context else { return OSStatus(eventNotHandledErr) }
            var id = EventHotKeyID()
            let status = GetEventParameter(event, EventParamName(kEventParamDirectObject),
                                           EventParamType(typeEventHotKeyID), nil,
                                           MemoryLayout<EventHotKeyID>.size, nil, &id)
            guard status == noErr, id.signature == HotKeys.signature else { return OSStatus(eventNotHandledErr) }
            let keys = Unmanaged<HotKeys>.fromOpaque(context).takeUnretainedValue()
            guard let (action, registration) = keys.registered.first(where: { $0.value.delivery.id == id.id }) else {
                return OSStatus(eventNotHandledErr)
            }
            if GetEventKind(event) == UInt32(kEventHotKeyReleased) {
                keys.pressed.remove(action)
            } else if keys.pressed.insert(action).inserted {
                // Keep menu tracking and lifecycle changes out of the Carbon callback.
                let deliver = registration.delivery.pending { [weak keys] in keys?.onFire?(action) }
                keys.enqueue(deliver)
            }
            return noErr
        }
        return InstallEventHandler(GetApplicationEventTarget(), callback, spec.count, spec,
                                   Unmanaged.passUnretained(self).toOpaque(), &handler) == noErr
    }
}

/// A failed start drops the local owner. A successful start keeps it until recovery.
final class PresentationShortcuts {
    let alternateUnavailable: Bool
    private let unregister: (HotKeys.Action) -> Void
    private let registeredAlternate: Bool

    init?(alternate: Shortcut, register: (Shortcut, HotKeys.Action) -> Bool,
          unregister: @escaping (HotKeys.Action) -> Void) {
        guard register(.presentationDefault, .presentation) else { return nil }
        self.unregister = unregister
        registeredAlternate = alternate != .presentationDefault && register(alternate, .presentationAlternate)
        alternateUnavailable = alternate != .presentationDefault && !registeredAlternate
    }

    deinit {
        if registeredAlternate { unregister(.presentationAlternate) }
        unregister(.presentation)
    }
}

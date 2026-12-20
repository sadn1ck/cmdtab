import AppKit
import CoreGraphics

final class GlobalShortcutMonitor {
    var settings: AppSettings
    var onCommand: ((SwitcherCommand) -> Void)?
    var isSwitcherVisible: (() -> Bool)?
    var shouldPassShortcutToSystem: (() -> Bool)?

    private(set) var isRunning = false

    private var isPassingShortcutToSystem = false
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?

    init(settings: AppSettings) {
        self.settings = settings
    }

    deinit {
        stop()
    }

    func start() {
        let mask = (1 << CGEventType.keyDown.rawValue)
            | (1 << CGEventType.keyUp.rawValue)
            | (1 << CGEventType.flagsChanged.rawValue)

        tap = CGEvent.tapCreate(
            tap: .cghidEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: CGEventMask(mask),
            callback: { _, type, event, userInfo in
                let monitor = Unmanaged<GlobalShortcutMonitor>.fromOpaque(userInfo!).takeUnretainedValue()
                return monitor.handle(type, event)
            },
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        )

        guard let tap else {
            isRunning = false
            return
        }

        source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        isRunning = true
    }

    func stop() {
        if let tap {
            CGEvent.tapEnable(tap: tap, enable: false)
            CFMachPortInvalidate(tap)
        }
        if let source {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
        }
        tap = nil
        source = nil
        isPassingShortcutToSystem = false
        isRunning = false
    }

    private func handle(_ type: CGEventType, _ event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap {
                CGEvent.tapEnable(tap: tap, enable: true)
            }
            return Unmanaged.passUnretained(event)
        }

        switch type {
        case .keyDown:
            return handleKeyDown(event)
        case .keyUp:
            return handleKeyUp(event)
        case .flagsChanged:
            handleFlagsChanged(event)
            return Unmanaged.passUnretained(event)
        default:
            return Unmanaged.passUnretained(event)
        }
    }

    private func handleKeyDown(_ event: CGEvent) -> Unmanaged<CGEvent>? {
        let keyCode = CGKeyCode(event.getIntegerValueField(.keyboardEventKeycode))

        if isSwitcherVisible?() == true, let command = switcherCommand(for: keyCode) {
            if case .perform = command {
                // Without Cmd the tap missed its release: close the panel and let the
                // letter reach the app instead of quitting or closing something.
                guard modifierFlags(event.flags).contains(settings.modifierFlags) else {
                    send(.commit)
                    return Unmanaged.passUnretained(event)
                }
                // Holding Cmd-W or Cmd-Q must not act on the next row too.
                guard event.getIntegerValueField(.keyboardEventAutorepeat) == 0 else { return nil }
            }
            send(command)
            return nil
        }

        guard let scope = scope(for: keyCode), modifierFlags(event.flags).contains(settings.modifierFlags) else {
            return Unmanaged.passUnretained(event)
        }

        // Leave fullscreen Spaces and ignored apps to the system's app switcher.
        if isPassingShortcutToSystem {
            return Unmanaged.passUnretained(event)
        }
        if isSwitcherVisible?() != true, shouldPassShortcutToSystem?() == true {
            isPassingShortcutToSystem = true
            return Unmanaged.passUnretained(event)
        }

        let direction: ShortcutDirection = isReverseShortcut(event.flags) ? .backward : .forward
        send(.shortcut(scope, direction))
        return nil
    }

    private func handleKeyUp(_ event: CGEvent) -> Unmanaged<CGEvent>? {
        let keyCode = CGKeyCode(event.getIntegerValueField(.keyboardEventKeycode))
        guard scope(for: keyCode) != nil, isSwitcherVisible?() == true else {
            return Unmanaged.passUnretained(event)
        }

        return nil
    }

    private func handleFlagsChanged(_ event: CGEvent) {
        let modifiers = modifierFlags(event.flags)
        if !modifiers.contains(settings.modifierFlags) {
            isPassingShortcutToSystem = false
        }
        guard isSwitcherVisible?() == true,
              !modifiers.contains(settings.modifierFlags) else {
            return
        }

        send(.commit)
    }

    private func scope(for keyCode: CGKeyCode) -> SwitcherScope? {
        switch keyCode {
        case settings.keyCode: .allApps
        case settings.frontAppKeyCode: .frontApp
        default: nil
        }
    }

    // Keys that only mean something while the switcher is open.
    private func switcherCommand(for keyCode: CGKeyCode) -> SwitcherCommand? {
        switch keyCode {
        case 53: .cancel
        case 36, 76: .commit
        case 125: .move(.forward)
        case 126: .move(.backward)
        case 13: .perform(.close)
        case 12: .perform(.quit)
        case 46: .perform(.minimize)
        case 4: .perform(.hide)
        default: nil
        }
    }

    private func send(_ command: SwitcherCommand) {
        DispatchQueue.main.async { [weak self] in self?.onCommand?(command) }
    }

    private func modifierFlags(_ flags: CGEventFlags) -> CGEventFlags {
        flags.intersection(ShortcutModifierMask)
    }

    private func isReverseShortcut(_ flags: CGEventFlags) -> Bool {
        modifierFlags(flags).contains(.maskShift) && !settings.modifierFlags.contains(.maskShift)
    }
}

enum ShortcutDirection {
    case forward
    case backward
}

enum SwitcherScope {
    case allApps
    case frontApp
}

enum SwitcherCommand {
    case shortcut(SwitcherScope, ShortcutDirection)
    case move(ShortcutDirection)
    case perform(WindowAction)
    case commit
    case cancel
}

import ApplicationServices
import CoreGraphics
import Foundation

/// Listens to global keyboard events with a listen-only CGEventTap.
///
/// The tap never modifies or suppresses events, so typing behaves exactly as
/// before. Creating the tap requires Accessibility permission; `start()`
/// returns `false` when macOS has not granted it yet.
final class KeyMonitor {
    static let modifierKeyCodes: Set<CGKeyCode> = [54, 55, 56, 57, 58, 59, 60, 61, 62, 63]

    var onKeyDown: ((CGKeyCode, _ isRepeat: Bool) -> Void)?
    var onKeyUp: ((CGKeyCode) -> Void)?

    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private(set) var isRunning = false

    static var hasAccessibilityPermission: Bool {
        AXIsProcessTrusted()
    }

    /// Shows the system prompt that leads to System Settings → Privacy &
    /// Security → Accessibility. Returns the current trust state.
    @discardableResult
    static func requestAccessibilityPermission() -> Bool {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true]
        return AXIsProcessTrustedWithOptions(options as CFDictionary)
    }

    @discardableResult
    func start() -> Bool {
        guard !isRunning else { return true }
        guard AXIsProcessTrusted() else { return false }

        let mask =
            (CGEventMask(1) << CGEventType.keyDown.rawValue)
            | (CGEventMask(1) << CGEventType.keyUp.rawValue)
            | (CGEventMask(1) << CGEventType.flagsChanged.rawValue)

        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .listenOnly,
            eventsOfInterest: mask,
            callback: keyEventCallback,
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else {
            return false
        }

        eventTap = tap
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        runLoopSource = source
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        isRunning = true
        return true
    }

    func stop() {
        if let source = runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
            runLoopSource = nil
        }
        if let tap = eventTap {
            CGEvent.tapEnable(tap: tap, enable: false)
            CFMachPortInvalidate(tap)
            eventTap = nil
        }
        isRunning = false
    }

    fileprivate func handle(type: CGEventType, event: CGEvent) {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap = eventTap {
                CGEvent.tapEnable(tap: tap, enable: true)
            }
            return
        }

        guard type == .keyDown || type == .keyUp || type == .flagsChanged else { return }

        let rawKeyCode = event.getIntegerValueField(.keyboardEventKeycode)
        let keyCode = CGKeyCode(truncatingIfNeeded: rawKeyCode)

        if type == .flagsChanged {
            guard Self.modifierKeyCodes.contains(keyCode),
                  let flag = Self.modifierFlag(for: keyCode) else { return }
            let isDown = event.flags.contains(flag)
            emit {
                if isDown {
                    self.onKeyDown?(keyCode, false)
                } else {
                    self.onKeyUp?(keyCode)
                }
            }
            return
        }

        let isRepeat = event.getIntegerValueField(.keyboardEventAutorepeat) != 0
        emit {
            if type == .keyDown {
                self.onKeyDown?(keyCode, isRepeat)
            } else {
                self.onKeyUp?(keyCode)
            }
        }
    }

    /// Event-tap callbacks are delivered on the main run loop because that is
    /// where the source was added. Keep the main-thread guarantee explicit.
    private func emit(_ block: @escaping () -> Void) {
        if Thread.isMainThread {
            block()
        } else {
            DispatchQueue.main.async(execute: block)
        }
    }

    private static func modifierFlag(for keyCode: CGKeyCode) -> CGEventFlags? {
        switch keyCode {
        case 54, 55:
            return .maskCommand
        case 56, 60:
            return .maskShift
        case 57:
            return .maskAlphaShift
        case 58, 61:
            return .maskAlternate
        case 59, 62:
            return .maskControl
        case 63:
            return .maskSecondaryFn
        default:
            return nil
        }
    }
}

private let keyEventCallback: CGEventTapCallBack = { _, type, event, refcon in
    if let refcon {
        let monitor = Unmanaged<KeyMonitor>.fromOpaque(refcon).takeUnretainedValue()
        monitor.handle(type: type, event: event)
    }
    return Unmanaged.passUnretained(event)
}

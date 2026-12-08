import AppKit
import ApplicationServices

// Undocumented macOS APIs. All are long-stable and used by other open-source window managers
// (AltTab, yabai, Hammerspoon). Each use has a public-API fallback where one exists.

@_silgen_name("CGSSetSymbolicHotKeyEnabled")
private func CGSSetSymbolicHotKeyEnabled(_ hotKey: Int32, _ enabled: Bool) -> Int32

@_silgen_name("_AXUIElementGetWindow")
private func _AXUIElementGetWindow(_ element: AXUIElement, _ wid: UnsafeMutablePointer<CGWindowID>) -> AXError

@_silgen_name("_AXUIElementCreateWithRemoteToken")
private func _AXUIElementCreateWithRemoteToken(_ token: CFData) -> Unmanaged<AXUIElement>?

@_silgen_name("GetProcessForPID")
private func juggleGetProcessForPID(_ pid: pid_t, _ psn: UnsafeMutablePointer<ProcessSerialNumber>) -> OSStatus

// SkyLight symbols aren't in the SDK's link stubs, so resolve them at runtime.
private typealias SetFrontProcessFn = @convention(c) (UnsafeMutablePointer<ProcessSerialNumber>, CGWindowID, UInt32) -> CGError
private typealias PostEventRecordFn = @convention(c) (UnsafeMutablePointer<ProcessSerialNumber>, UnsafeMutablePointer<UInt8>) -> CGError

private enum SkyLight {
    static let handle = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY)
    static let setFrontProcess: SetFrontProcessFn? = symbol("_SLPSSetFrontProcessWithOptions")
    static let postEventRecord: PostEventRecordFn? = symbol("SLPSPostEventRecordTo")

    private static func symbol<T>(_ name: String) -> T? {
        guard let handle, let sym = dlsym(handle, name) else { return nil }
        return unsafeBitCast(sym, to: T.self)
    }
}

/// The built-in macOS ⌘Tab (1), ⌘⇧Tab (2) and ⌘` (6) shortcuts.
enum SystemSwitcher {
    static func setEnabled(_ enabled: Bool) {
        for hotKey: Int32 in [1, 2, 6] { _ = CGSSetSymbolicHotKeyEnabled(hotKey, enabled) }
    }
}

enum Private {
    static func windowID(of element: AXUIElement) -> CGWindowID? {
        var id: CGWindowID = 0
        return _AXUIElementGetWindow(element, &id) == .success && id != 0 ? id : nil
    }

    /// The public AX API only returns windows on the current Space. Windows on other Spaces can be
    /// reached by creating AX elements from "remote tokens" (pid + element id) and probing ids.
    /// Probes element ids from `start` until all wanted windows are found, the deadline passes,
    /// or ids run out. `next` is where to resume; `exhausted` means the id range ran out.
    static func remoteWindowElements(pid: pid_t, wanted: Set<CGWindowID>, start: UInt64, deadline: DispatchTime)
        -> (found: [CGWindowID: AXUIElement], next: UInt64, exhausted: Bool) {
        var found: [CGWindowID: AXUIElement] = [:]
        var remaining = wanted
        var token = Data(count: 20)
        token.withUnsafeMutableBytes { raw in
            raw.storeBytes(of: pid, toByteOffset: 0, as: Int32.self)
            raw.storeBytes(of: Int32(0), toByteOffset: 4, as: Int32.self)
            raw.storeBytes(of: Int32(0x636F_636F), toByteOffset: 8, as: Int32.self) // 'coco'
        }
        for elementID in start..<maxElementID {
            if remaining.isEmpty { return (found, 0, false) }
            if DispatchTime.now() > deadline { return (found, elementID, false) }
            token.withUnsafeMutableBytes { $0.storeBytes(of: elementID, toByteOffset: 12, as: UInt64.self) }
            guard let element = _AXUIElementCreateWithRemoteToken(token as CFData)?.takeRetainedValue(),
                  let wid = windowID(of: element), remaining.contains(wid) else { continue }
            found[wid] = element
            remaining.remove(wid)
        }
        return (found, 0, remaining.isEmpty ? false : true)
    }

    static let maxElementID: UInt64 = 1000

    /// Brings one specific window to the front, switching Spaces if needed, even when Juggle is not
    /// the active app (where macOS 14+ may ignore NSRunningApplication.activate()).
    static func focus(pid: pid_t, windowID: CGWindowID) -> Bool {
        guard let setFront = SkyLight.setFrontProcess, let post = SkyLight.postEventRecord else { return false }
        var psn = ProcessSerialNumber()
        guard juggleGetProcessForPID(pid, &psn) == noErr else { return false }
        guard setFront(&psn, windowID, 0x200 /* userGenerated */) == .success else { return false }
        // Synthesize the "make key window" event record the WindowServer sends on a click.
        var bytes = [UInt8](repeating: 0, count: 0xF8)
        bytes[0x04] = 0xF8
        bytes[0x3A] = 0x10
        withUnsafeBytes(of: windowID) { for (i, b) in $0.enumerated() { bytes[0x3C + i] = b } }
        for i in 0x20..<0x30 { bytes[i] = 0xFF }
        bytes[0x08] = 0x01
        _ = post(&psn, &bytes)
        bytes[0x08] = 0x02
        _ = post(&psn, &bytes)
        return true
    }
}

import AppKit
import ScreenCaptureKit
import Darwin

/// A single in-memory image of the selected window. Permission is requested only
/// by requestAccess(), which the UI calls from its explicit enable button.
@MainActor
enum WindowPreview {
    static var authorized: Bool { CGPreflightScreenCaptureAccess() }
    static func requestAccess() -> Bool { CGRequestScreenCaptureAccess() }

    private typealias WindowIDFunction = @convention(c) (AXUIElement, UnsafeMutablePointer<CGWindowID>) -> AXError
    nonisolated private static let windowIDFunction: WindowIDFunction? = {
        guard let library = dlopen("/System/Library/Frameworks/ApplicationServices.framework/Frameworks/HIServices.framework/HIServices", RTLD_LAZY),
              let address = dlsym(library, "_AXUIElementGetWindow") else { return nil }
        return unsafeBitCast(address, to: WindowIDFunction.self)
    }()

    /// The WindowServer number of an Accessibility window.
    nonisolated static func windowID(of window: AXUIElement) -> CGWindowID? {
        guard let windowIDFunction else { return nil }
        var id: CGWindowID = 0
        guard windowIDFunction(window, &id) == .success, id != kCGNullWindowID else { return nil }
        return id
    }

    /// `dialogs` also accepts a dialog or full-screen window, which only App Control reads.
    private static func identity(_ ref: WindowRef, dialogs: Bool = false) -> CGWindowID? {
        var process: pid_t = 0
        guard ref.valid || (dialogs && !ref.app.isTerminated && AXUIElementGetPid(ref.window, &process) == .success
                            && process == ref.app.processIdentifier), ref.window.title ?? "" == ref.title,
              ref.window.value(kAXMinimizedAttribute) as? Bool != true else { return nil }
        return windowID(of: ref.window)
    }

    // Some Office grid cells have no AXWindow parent. In that case use the
    // first visible window covering the point and require the exact same ID.
    static func ownsPoint(_ point: CGPoint, ref: WindowRef) -> Bool {
        guard let id = identity(ref),
              let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
                as? [[String: Any]] else { return false }
        for row in list {
            guard let bounds = row[kCGWindowBounds as String] as? [String: Any],
                  let frame = CGRect(dictionaryRepresentation: bounds as CFDictionary),
                  frame.contains(point), (row[kCGWindowAlpha as String] as? Double ?? 1) > 0 else { continue }
            return row[kCGWindowNumber as String] as? CGWindowID == id &&
                row[kCGWindowOwnerPID as String] as? pid_t == ref.app.processIdentifier
        }
        return false
    }

    static func image(for ref: WindowRef, maxDimension: CGFloat = 1024, dialogs: Bool = false) async -> NSImage? {
        guard authorized, !Task.isCancelled, let id = identity(ref, dialogs: dialogs) else { return nil }
        do {
            let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: false)
            guard !Task.isCancelled, authorized, identity(ref, dialogs: dialogs) == id else { return nil }
            let matches = content.windows.filter {
                $0.windowID == id && $0.owningApplication?.processID == ref.app.processIdentifier
            }
            guard matches.count == 1, let window = matches.first,
                  window.frame.width > 0, window.frame.height > 0 else { return nil }
            let filter = SCContentFilter(desktopIndependentWindow: window)
            let config = SCStreamConfiguration()
            let scale = min(1, maxDimension / max(window.frame.width, window.frame.height))
            config.width = max(1, Int(window.frame.width * scale))
            config.height = max(1, Int(window.frame.height * scale))
            config.showsCursor = false
            config.scalesToFit = true
            config.preservesAspectRatio = true
            config.ignoreShadowsSingleWindow = true
            if #available(macOS 14.2, *) { config.includeChildWindows = false }
            let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
            guard !Task.isCancelled, authorized, identity(ref, dialogs: dialogs) == id else { return nil }
            return NSImage(cgImage: image, size: NSSize(width: image.width, height: image.height))
        } catch {
            return nil
        }
    }
}

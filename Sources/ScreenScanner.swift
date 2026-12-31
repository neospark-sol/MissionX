import AppKit
import ApplicationServices

/// Only the selected foreground window may supply controls. All image processing
/// stays local and the model sees a filtered list of choices, never coordinates.
@MainActor struct ScreenScanner {
    struct Control {
        let node: AXUIElement
        let path: [String]
        let frame: CGRect?
        let identifier: String?
        let visual: Bool
        var menu: Bool { path.count > 1 }
        var label: String { (menu ? "Menu " : "Button ") + path.joined(separator:" > ") }
    }
    struct Shot {
        let ref: WindowRef
        let frame: CGRect
        let image: CGImage
        let controls: [Control]
    }

    static func focused(_ app: InstalledApp, remote: Bool) throws -> WindowRef {
        guard AppNavigator.available(remote) else { throw AppFailure.locked }
        guard let live = app.running, live.isActive, AXIsProcessTrusted(), MissionControl.root() == nil else { throw AppFailure.focus }
        let ax = AXUIElementCreateApplication(live.processIdentifier)
        AXUIElementSetMessagingTimeout(ax,0.18)
        guard let w = ax.value(kAXFocusedWindowAttribute), CFGetTypeID(w) == AXUIElementGetTypeID() else { throw AppFailure.focus }
        let window = w as! AXUIElement
        guard let frame = window.frame, frame.width > 0, frame.height > 0,
              window.value(kAXModalAttribute) as? Bool != true,
              window.value(kAXMinimizedAttribute) as? Bool != true,
              !window.children.contains(where:{ $0.role == kAXSheetRole || $0.role == "AXDialog" }) else { throw AppFailure.focus }
        if let el = ax.value(kAXFocusedUIElementAttribute), CFGetTypeID(el) == AXUIElementGetTypeID(),
           (el as! AXUIElement).subrole == kAXSecureTextFieldSubrole { throw ScreenFailure.protectedApp }
        let ref = WindowRef(app:live,window:window,title:window.title ?? "",size:frame.size)
        guard ref.valid else { throw AppFailure.focus }
        return ref
    }

    static func verify(_ ref: WindowRef, app: InstalledApp, remote: Bool, frame: CGRect) throws {
        let now = try focused(app,remote:remote)
        guard now.app == ref.app, CFEqual(ref.window,now.window), now.title == ref.title,
              now.window.frame == frame else { throw ScreenFailure.changed }
    }

    static func capture(_ app: InstalledApp, remote: Bool, context: String) async throws -> Shot {
        let ref = try focused(app,remote:remote)
        guard let frame = ref.window.frame, let image = await WindowPreview.image(for:ref,maxDimension:2304)?
            .cgImage(forProposedRect:nil,context:nil,hints:nil) else { throw ScreenFailure.capture }
        let labels = await Task.detached { (try? OfficeVision.read(image)) ?? [] }.value
        try verify(ref,app:app,remote:remote,frame:frame)
        let ax = AXUIElementCreateApplication(ref.app.processIdentifier)
        AXUIElementSetMessagingTimeout(ax,0.15)
        var found = [Control]()
        let deadline = Date().addingTimeInterval(2.5)
        // Use actual titles and roles only, never text field values or static text.
        let buttons = ["AXButton","AXCheckBox","AXRadioButton","AXTab","AXPopUpButton","AXMenuButton","AXDisclosureTriangle"]
        let groups = ["AXWindow","AXGroup","AXToolbar","AXScrollArea","AXTabGroup","AXSplitGroup","AXWebArea","AXList","AXRadioGroup","AXLayoutArea"]
        var queue = [ref.window], pos = 0
        while pos < queue.count && pos < 480 && Date() < deadline {
            let el = queue[pos]; pos += 1
            let role = el.role ?? ""
            if groups.contains(role), queue.count < 500 { queue.append(contentsOf:el.children.prefix(50)) }
            guard buttons.contains(role), el.value(kAXEnabledAttribute) as? Bool == true,
                  ![kAXCloseButtonSubrole,kAXMinimizeButtonSubrole,kAXZoomButtonSubrole,kAXFullScreenButtonSubrole].contains(el.subrole ?? ""),
                  let box = el.frame, box.width > 1, box.height > 1, frame.contains(CGPoint(x:box.midX,y:box.midY)) else { continue }
            let names = [el.title,el.value(kAXDescriptionAttribute) as? String].compactMap { $0 }.filter { !$0.isEmpty }
            let hits = labels.filter { item in
                guard let point = OfficeVision.coordinate(item.center,frame:frame) else { return false }
                return box.contains(point) && ScreenPolicy.allowed(item.text,context:context)
            }
            let name = names.first ?? (hits.count == 1 ? hits[0].text : "")
            guard ScreenPolicy.allowed(name,context:context) else { continue }
            found.append(Control(node:el,path:[name],frame:box,identifier:el.identifier,visual:names.isEmpty))
        }
        // OCR can locate controls that are absent from the traversable AX tree.
        // Require a real enabled button owned by this window even for those hits.
        for label in labels.prefix(160) where Date() < deadline {
            guard ScreenPolicy.allowed(label.text,context:context),
                  let p = OfficeVision.coordinate(label.center,frame:frame),
                  !found.contains(where:{ $0.frame?.contains(p) == true }) else { continue }
            var node: AXUIElement?
            guard AXUIElementCopyElementAtPosition(ax,Float(p.x),Float(p.y),&node) == .success, let el = node,
                  buttons.contains(el.role ?? ""), el.value(kAXEnabledAttribute) as? Bool == true,
                  let window = el.value(kAXWindowAttribute), CFEqual(window,ref.window),
                  let box = el.frame, box.contains(p), (el.title ?? "").isEmpty,
                  (el.value(kAXDescriptionAttribute) as? String ?? "").isEmpty else { continue }
            found.append(Control(node:el,path:[label.text],frame:box,identifier:el.identifier,visual:true))
        }
        func collect(_ el: AXUIElement, path: [String]) {
            guard path.count <= 4, Date() < deadline, found.count < 150 else { return }
            let menus = el.children.filter { $0.role == kAXMenuRole }
            if menus.isEmpty && path.count > 1 && el.value(kAXEnabledAttribute) as? Bool == true {
                found.append(Control(node:el,path:path,frame:nil,identifier:nil,visual:false))
            }
            for menu in menus {
                for item in menu.children.prefix(80) {
                    guard Date() < deadline else { return }
                    guard item.role == kAXMenuItemRole, let title = item.title,
                          ScreenPolicy.allowed(title,context:context) else { continue }
                    collect(item,path:path+[title])
                }
            }
        }
        if let bar = ax.value(kAXMenuBarAttribute), CFGetTypeID(bar) == AXUIElementGetTypeID() {
            for top in (bar as! AXUIElement).children.dropFirst() where top.role == kAXMenuBarItemRole {
                guard let name = top.title, ScreenPolicy.allowed(name,context:context) else { continue }
                collect(top,path:[name])
            }
        }
        let counts = Dictionary(grouping:found,by:{ $0.label.lowercased() })
        let unique = found.filter { counts[$0.label.lowercased()]?.count == 1 }
        try verify(ref,app:app,remote:remote,frame:frame)
        return Shot(ref:ref,frame:frame,image:image,controls:unique)
    }

    static func press(_ chosen: Control, before: Shot, app: InstalledApp, remote: Bool, context: String) async throws -> String {
        try verify(before.ref,app:app,remote:remote,frame:before.frame)
        let fresh = try await capture(app,remote:remote,context:context)
        guard let target = fresh.controls.first(where:{ $0.path == chosen.path }),
              CFEqual(target.node,chosen.node), target.frame == chosen.frame,
              target.identifier == chosen.identifier, target.visual == chosen.visual else { throw ScreenFailure.changed }
        if let box = target.frame {
            let center = CGPoint(x:box.midX,y:box.midY)
            let relative = CGPoint(x:(center.x-before.frame.minX)/before.frame.width,y:(center.y-before.frame.minY)/before.frame.height)
            guard WindowPreview.ownsPoint(center,ref:before.ref),
                  OfficeVision.sameTarget(before.image,fresh.image,point:relative) else { throw ScreenFailure.changed }
        }
        try verify(before.ref,app:app,remote:remote,frame:before.frame)
        guard target.node.value(kAXEnabledAttribute) as? Bool == true, target.node.press() else { throw ScreenFailure.press }
        // Do not retry a timed-out action. Acknowledgement is not proof of a larger task.
        try await Task.sleep(for:.milliseconds(450))
        guard AppNavigator.available(remote) else { throw AppFailure.locked }
        if app.id == "com.apple.calculator", target.path.first == "View", let mode = target.path.last,
           ["Basic","Scientific","Programmer"].contains(mode),
           let toolbar = before.ref.window.children.first(where:{ $0.role == kAXToolbarRole }),
           toolbar.children.contains(where:{ $0.identifier?.hasPrefix("Mode: " + mode.lowercased() + ";") == true }) {
            return "menu_selected"
        }
        if target.menu, let mark = target.node.value(kAXMenuItemMarkCharAttribute) as? String, !mark.isEmpty { return "menu_selected" }
        if let opposite = ["Show Sidebar":"Hide Sidebar","Hide Sidebar":"Show Sidebar"][target.path[0]],
           [target.node.title,target.node.value(kAXDescriptionAttribute) as? String].contains(opposite) { return "button_toggled" }
        return "press_acknowledged"
    }
}

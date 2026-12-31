import AppKit
import ApplicationServices

/// Narrow tool surface for the authenticated remote bridge. Window tokens stay
/// in memory and identify one exact AX object for no more than five minutes.
@MainActor
final class RemoteTools {
    private struct Lease {
        let ref: WindowRef
        let expires: Date
    }
    private var leases = [String: Lease]()
    private var reviewID: UUID?
    private var changing: Bool { reviewID != nil }
    private let sizing = PaletteModel()
    private var activity = ActivityLog()
    private var warpBusy = false

    /// Show the owner what a chat just asked for. A sent picture, an unlock, a lock and an
    /// approved step are always shown.
    private static func announce(_ tool: String, _ args: [String: Any], _ outcome: String, failed: Bool) {
        // App Control has a banner of its own for the whole run. Only a start that was refused has none.
        guard !AppControl.names.contains(tool) || (tool == "missionx_control_start" && failed) else { return }
        guard ActivityLog.recorded.contains(tool), AwayMode.shared.console == .unlocked,
              RemoteOptions.banner || ["missionx_window_image", "missionx_unlock", "missionx_lock", "missionx_approve_step"].contains(tool) else { return }
        let symbol: String
        switch tool {
        case "missionx_window_image": symbol = "camera.viewfinder"
        case "missionx_unlock": symbol = failed ? "lock" : "lock.open"
        case "missionx_lock": symbol = "lock"
        default: symbol = "bubble.left.and.text.bubble.right"
        }
        OrderBanner.shared.show(order: ActivityLog.notice(tool, args), outcome: outcome, failed: failed, symbol: symbol)
    }
    /// A JPEG small enough for one bridge reply, or nil.
    static func jpeg(_ image: NSImage, limit: Int = 350_000) -> Data? {
        guard let source = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        let bitmap = NSBitmapImageRep(cgImage: source)
        for quality in [0.6, 0.45, 0.3] {
            if let data = bitmap.representation(using: .jpeg, properties: [.compressionFactor: quality]), data.count <= limit { return data }
        }
        return nil
    }

    func handle(_ data: Data, reply: @escaping (Data) -> Void) {
        func respond(_ result: [String: Any]) {
            reply((try? JSONSerialization.data(withJSONObject: result, options: [.sortedKeys])) ?? Data("{\"ok\":false,\"error\":\"Encoding failed\"}".utf8))
        }
        guard data.count <= BridgeRequest.maximumBody,
              let request = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              Set(request.keys).union(["client"]) == ["name", "arguments", "client"], case let sender = UnlockGate.sender(request), sender != .invalid,
              let name = request["name"] as? String,
              let args = request["arguments"] as? [String: Any] else { respond(["ok": false, "error": "Invalid tool request."]); return }
        // `client` goes to the gate only. It is never kept, shown or sent back.
        // Every reply gains one speakable line, and every order is remembered for missionx_activity.
        func fail(_ message: String) {
            activity.record(tool: name, args: args, result: nil, error: message)
            Self.announce(name, args, message, failed: true)
            respond(["ok": false, "error": message])
        }
        func done(_ result: [String: Any]) {
            var result = result
            if result["spoken"] == nil, let line = Spoken.line(name, result) { result["spoken"] = line }
            activity.record(tool: name, args: args, result: result, error: nil)
            if name == "missionx_screen_status" { activity.settle(result) }
            if UnlockGate.advanced.contains(name) { activity.follow(result) }
            if AppControl.names.contains(name), let outcome = AppControl.shared.outcome { activity.control(outcome) }
            Self.announce(name, args, result["spoken"] as? String ?? "Done.", failed: false)
            respond(["ok": true, "result": result])
        }
        let away = AwayMode.shared
        let state = away.console
        if state != .unlocked { leases.removeAll(); RemoteFind.shared.clear() }
        if name == "missionx_phone_status", args.isEmpty, !away.enabled, state != .unavailable {
            done(["awayEnabled": false, "queueEnabled": false, "healthEnabled": false])
            return
        }
        guard state.permits(name, away: away.enabled, health: away.healthEnabled, queue: away.queueEnabled,
                            officeSaving: away.officeSaving) else {
            if name == "missionx_save_office", state != .unavailable, !away.officeSaving {
                fail("Enable automatic Office saving in the MissionX Away Mode panel on this Mac.")
                return
            }
            fail("Unlock the Mac or check its Away Mode permissions.")
            return
        }
        func parameter(_ key: String) -> String? {
            guard Set(args.keys) == [key], let text = args[key] as? String,
                  !text.isEmpty, text.utf8.count <= 512 else { return nil }
            return text
        }
        leases = leases.filter { $0.value.expires > Date() }
        if ["missionx_status", "missionx_phone_status", "missionx_health"].contains(name) {
            guard args.isEmpty else { fail("This tool takes no arguments."); return }
            var info: [String: Any] = ["version": Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "unknown",
                                       "unattendedOfficeSaving": away.officeSaving,
                                       "locked": state == .locked, "awayEnabled": away.enabled,
                                       "queueEnabled": away.enabled && away.queueEnabled,
                                       "healthEnabled": away.enabled && away.healthEnabled]
            if state == .unlocked { info["accessibility"] = AXIsProcessTrusted(); info["screenCapture"] = WindowPreview.authorized }
            if state == .unlocked && name == "missionx_status" {
                info["advancedEnabled"] = RemoteOptions.advanced
                // True for any connected app that holds the unlock, not only the one asking.
                info["advancedUnlocked"] = RemoteGate.shared.open
                // The switch only. Which apps are allowed is never said.
                info["appControlEnabled"] = RemoteOptions.appControl
            }
            if name != "missionx_status" && away.healthEnabled { info["health"] = MacHealth.snapshot() }
            if name == "missionx_health" && away.healthEnabled {
                if away.enabled && away.queueEnabled { away.queue.prune(); info["pending"] = away.queue.items.count }
                // Busiest app names are read only on an unlocked Mac, and dropped if it locks meanwhile.
                let base = info
                Task {
                    var info = base
                    async let system = MacVitals.system(includeApps: state == .unlocked)
                    async let network = MacVitals.network()
                    var readings = await system
                    info["network"] = await network
                    // Checked after both readings, so a lock during either one still removes the names.
                    if AwayMode.shared.console != .unlocked {
                        readings["busiestByCpu"] = nil; readings["busiestByMemory"] = nil
                        info["locked"] = true; info["accessibility"] = nil; info["screenCapture"] = nil
                    }
                    info["system"] = readings
                    done(info)
                }
                return
            }
            if away.enabled && away.queueEnabled {
                away.queue.prune()
                info["pending"] = away.queue.items.count
                if name == "missionx_phone_status" {
                    info["requests"] = away.queue.items.map { $0.summary }
                    if away.queue.storageError { info["queueEnabled"] = false }
                }
            }
            done(info)
            return
        }
        if name == "missionx_activity" {
            guard args.isEmpty else { fail("This tool takes no arguments."); return }
            // While locked only the order text the chat sent and its last state are returned.
            // Result details and live task receipts need an unlocked Mac.
            let unlocked = state == .unlocked
            if let outcome = AppControl.shared.outcome { activity.control(outcome) }
            var info: [String: Any] = ["locked": state == .locked,
                "orders": activity.recent(details: unlocked) { unlocked ? ScreenTask.shared.snapshot($0) ?? RemoteAdvanced.shared.snapshot($0) : nil }]
            if away.enabled && away.queueEnabled {
                away.queue.prune()
                info["queued"] = away.queue.items.map { $0.summary }
            }
            done(info)
            return
        }
        if name == "missionx_network" {
            guard args.isEmpty else { fail("This tool takes no arguments."); return }
            Task { done(await MacVitals.network()) }
            return
        }
        if name == "missionx_queue" || name == "missionx_cancel_queued" || name == "missionx_phone_approve" {
            do {
                if name == "missionx_queue" {
                    guard Set(args.keys) == ["operation","target"], let operation = args["operation"] as? String,
                          let target = args["target"] as? String else { throw AwayError.invalid }
                    let item = try away.queue.enqueue(action: operation, target: target)
                    done(["id": item.id.uuidString.lowercased(), "expiresAt": item.expiresAt, "state": "queued",
                          "requiresLocalConfirmation": true])
                } else {
                    guard let text = parameter("id"), let id = UUID(uuidString: text) else { throw AwayError.invalid }
                    let approve = name == "missionx_phone_approve"
                    let item = try away.queue.update(id, approve: approve)
                    if approve && !item.approved && state == .unlocked { AwayPanel.shared.show() }
                    done(["state": approve ? "approved_for_local_review" : "cancelled"])
                }
            } catch { fail((error as? AwayError)?.rawValue ?? AwayError.storage.rawValue) }
            return
        }
        if name == "missionx_save_office" {
            guard let request = OfficeInbox(args) else {
                fail("Supply a create guide, a plain title up to 160 bytes and nonempty content up to 10,000 bytes.")
                return
            }
            Task {
                do {
                    let data = try await OfficeEncoder.shared.encode(request)
                    let current = away.console
                    let path = try request.publish(data, state: current, away: away.enabled,
                                                   enabled: away.officeSaving && RemoteAvailability.shared.listening)
                    done(["state": "saved", "path": path, "bytes": data.count,
                          "requiresLocalConfirmation": false, "locked": current == .locked,
                          "awayEnabled": away.enabled])
                } catch OfficeDocuments.Failure.invalidInput {
                    fail("Check CSV quoting, table size or the 100-slide limit.")
                } catch {
                    fail("Save failed. Check automatic Office saving, Away Mode and the private MissionX Inbox folder.")
                }
            }
            return
        }
        guard state == .unlocked else { fail("Unlock this Mac first."); return }
        if UnlockGate.names.contains(name) {
            guard UnlockGate.advanced.contains(name) else {
                do { done(try RemoteGate.shared.handle(name, args, client: sender.client)) }
                catch { fail(error.localizedDescription) }
                return
            }
            let pass: UnlockGate.Pass
            do { pass = try RemoteGate.shared.admit(name, client: sender.client) }
            catch { fail(error.localizedDescription); return }
            if AppControl.names.contains(name) {
                Task {
                    do { done(try await AppControl.shared.run(name, args, pass: pass) { self.readyForReview }) }
                    catch { fail(error.localizedDescription) }
                }
                return
            }
            Task {
                do { done(try await RemoteAdvanced.shared.run(name, args, pass: pass) { [weak self] in self?.readyForReview == true }) }
                catch { fail(error.localizedDescription) }
            }
            return
        }
        if name == "missionx_screen_status" {
            Task {
                do { done(try await ScreenTask.shared.status(args)) }
                catch { fail(error.localizedDescription) }
            }
            return
        }
        if name == "missionx_screen_task" {
            do { done(try ScreenTask.shared.handle(name,args)) }
            catch { fail(error.localizedDescription) }
            return
        }
        if AppTool.names.contains(name) {
            Task {
                do { done(try await AppTool.run(name,args)) }
                catch let unclear as AppTool.Unclear { fail(unclear.message) }
                catch { fail((error as? AppFailure)?.rawValue ?? (error as? ScreenFailure)?.rawValue ?? "App action interrupted.") }
            }
            return
        }
        if name == "missionx_open_found" {
            do { done(try RemoteFind.shared.open(args)) }
            catch { fail((error as? RemoteFind.Failure)?.rawValue ?? "The file could not be opened.") }
            return
        }
        if name == "missionx_find" {
            let request: RemoteFind.Request
            do { request = try RemoteFind.request(args) }
            catch { fail((error as? RemoteFind.Failure)?.rawValue ?? RemoteFind.Failure.options.rawValue); return }
            // Open windows first, matched on app name and title, then file names. A named folder is about files only.
            let inFolder = request.folder != nil
            guard !inFolder || RemoteFind.enabled else { fail(RemoteFind.Failure.off.rawValue); return }
            let words = request.query.map(DownloadDocument.words) ?? []
            var windows = [[String: Any]]()
            let trusted = AXIsProcessTrusted()
            if trusted && !inFolder {
                for app in Self.apps.prefix(100) where windows.count < 8 {
                    for ref in WindowIndex.windows(of: app).prefix(50) where windows.count < 8 && leases.count <= 450 {
                        let label = (app.localizedName ?? "") + " " + ref.displayName
                        guard words.allSatisfy({ label.localizedStandardContains($0) }) else { continue }
                        let id = UUID().uuidString.lowercased()
                        leases[id] = Lease(ref: ref, expires: Date().addingTimeInterval(300))
                        windows.append(["windowId": id, "app": app.localizedName ?? "Application", "title": String(ref.displayName.prefix(512))])
                    }
                }
            }
            Task {
                do {
                    var files = [[String: Any]]()
                    var note = inFolder ? "Newest first. Use a resultId with missionx_open_found." : "Use a windowId with missionx_focus, or a resultId with missionx_open_found."
                    var complete = trusted || inFolder
                    let filesSearched = RemoteFind.enabled
                    if filesSearched {
                        let found = try await RemoteFind.shared.search(request)
                        files = found.rows
                        if !found.complete { complete = false; note = (inFolder ? "The folder could not be read. macOS may be asking on the Mac for permission. " : "The file search did not finish, so files may be missing. ") + note }
                    } else { note = RemoteFind.Failure.off.rawValue + " Open windows were still searched." }
                    if !trusted && !inFolder { note = "Accessibility is off, so open windows were not searched. " + note }
                    done(["windows": windows, "files": files, "note": note, "complete": complete, "filesSearched": filesSearched,
                          "expiresInSeconds": 300])
                } catch { fail((error as? RemoteFind.Failure)?.rawValue ?? (error as? AppFailure)?.rawValue ?? "Search was interrupted.") }
            }
            return
        }
        if name == "missionx_warp" {
            guard Set(args.keys) == ["action"], let action = args["action"] as? String, ["connect", "disconnect"].contains(action) else {
                fail("Supply action as connect or disconnect."); return
            }
            guard RemoteOptions.warpControl else { fail("Turn on Allow WARP Control from Chats in the MissionX menu on this Mac first."); return }
            guard MacVitals.warpCLI != nil else { fail("Cloudflare WARP was not found in the Applications folder on this Mac."); return }
            guard !warpBusy else { fail("A WARP change is already in progress."); return }
            warpBusy = true
            // Reply first: changing the route can drop the connection this reply travels on.
            done(["state": action + "_requested",
                  "note": "The connection to this Mac may drop for a few seconds. Ask for missionx_network afterwards to confirm."])
            Task {
                try? await Task.sleep(nanoseconds: 1_500_000_000)
                defer { self.warpBusy = false }
                // The owner may have locked the Mac or switched this off since the reply.
                guard RemoteOptions.warpControl, AwayMode.shared.console == .unlocked, RemoteAvailability.shared.listening else {
                    let line = "Cloudflare WARP was left unchanged because the Mac was locked, Remote Control was paused or WARP control was switched off."
                    self.activity.conclude("missionx_warp", state: "cancelled", detail: line)
                    Self.announce(name, args, line, failed: true)
                    return
                }
                let state = await withCheckedContinuation { continuation in
                    DispatchQueue.global().async { continuation.resume(returning: MacVitals.warpSet(connect: action == "connect")) }
                }
                let reached = state == (action == "connect" ? "connected" : "disconnected")
                let line = state == nil ? "Cloudflare WARP did not accept the \(action) request."
                    : reached ? "Cloudflare WARP is now \(state!)." : "Cloudflare WARP reports \(state!) after the \(action) request."
                self.activity.conclude("missionx_warp", state: state ?? "failed", detail: line)
                Self.announce(name, args, line, failed: !reached)
            }
            return
        }
        if name == "missionx_window_image" {
            guard RemoteOptions.screenshots else { fail("Turn on Allow Window Screenshots to Chats in the MissionX menu on this Mac first."); return }
            guard let id = parameter("windowId"), let lease = leases[id], valid(lease) else {
                fail("Window token expired or changed. List the app windows again."); return
            }
            let ref = lease.ref
            guard !ScreenPolicy.protected(ref.app.bundleIdentifier ?? "password") else { fail("Pictures of that app are never sent."); return }
            guard WindowPreview.authorized else { fail("Allow Screen Recording for MissionX on this Mac first."); return }
            // Older systems cannot leave an attached sheet out of the picture.
            guard #available(macOS 14.2, *) else { fail("Window pictures need macOS 14.2 or later."); return }
            Task {
                var capture = await WindowPreview.image(for: ref, maxDimension: 1280)
                var encoded = capture.flatMap { Self.jpeg($0) }
                if capture != nil, encoded == nil {
                    capture = await WindowPreview.image(for: ref, maxDimension: 800)
                    encoded = capture.flatMap { Self.jpeg($0) }
                }
                guard AwayMode.shared.console == .unlocked, RemoteOptions.screenshots else {
                    fail("The Mac was locked or window pictures were switched off, so nothing was sent."); return
                }
                guard let picture = capture else { fail("That window could not be captured. Bring it on screen and try again."); return }
                guard let data = encoded else { fail("That window is too detailed to send as one picture."); return }
                done(["image": data.base64EncodedString(), "mimeType": "image/jpeg", "width": Int(picture.size.width),
                      "height": Int(picture.size.height), "app": ref.app.localizedName ?? "", "title": String(ref.displayName.prefix(200)),
                      "state": "sent"])
            }
            return
        }
        if name == "missionx_office_guides" {
            guard let query = parameter("query") else { fail("Supply an Office task or app name."); return }
            let matches = OfficeGuide.search(query)
            let direct = OfficeGuide.match(query)
            let ordered = (direct.map { [$0] } ?? []) + matches.filter { $0.id != direct?.id }
            done(["guides": ordered.map { guide -> [String: Any] in
                ["id": guide.id, "title": guide.title, "steps": guide.steps, "source": guide.source.absoluteString]
            }])
            return
        }
        if name == "missionx_review_office" {
            guard let proposal = OfficeProposal(args) else { fail("Use a known guide ID. Only create guides take draft text."); return }
            let studio = OfficeStudio.shared
            guard readyForReview, !studio.visible, !studio.busy, !FloatingAssistant.shared.isVisible else {
                fail("Finish the current review on the Mac first."); return
            }
            studio.show(proposal.guide, proposed: proposal.draft, fromChat: true)
            guard studio.visible else { fail("Office review could not open."); return }
            done(["state": "awaiting_local_review", "requiresLocalConfirmation": true])
            return
        }
        guard AXIsProcessTrusted() else { fail("Enable MissionX Accessibility access on this Mac."); return }
        switch name {
        case "missionx_list_apps":
            guard args.isEmpty else { fail("This tool takes no arguments."); return }
            let apps = Self.apps.prefix(100).map { app -> [String: Any] in
                ["app": app.localizedName ?? "Application", "listedWindows": WindowIndex.windows(of: app).count]
            }
            done(["apps": apps])
        case "missionx_list_windows":
            guard let exact = parameter("app") else { fail("Supply only an exact app name in app."); return }
            let matches = Self.apps.filter { $0.localizedName == exact }
            guard matches.count == 1, let app = matches.first else { fail("App name is unavailable or ambiguous."); return }
            // Refreshing an app invalidates its previous tokens and bounds memory.
            leases = leases.filter { $0.value.ref.app != app }
            guard leases.count <= 450 else { fail("Too many active window tokens. Wait five minutes."); return }
            let windows = WindowIndex.windows(of: app).prefix(50).map { ref -> [String: Any] in
                let id = UUID().uuidString.lowercased()
                leases[id] = Lease(ref: ref, expires: Date().addingTimeInterval(300))
                return ["windowId": id, "title": String(ref.displayName.prefix(512))]
            }
            done(["app": exact, "windows": windows, "expiresInSeconds": 300])
        case "missionx_list_workspaces":
            guard args.isEmpty else { fail("This tool takes no arguments."); return }
            done(["workspaces": WorkspaceStore.shared.saved.map { ["workspace": $0.name, "windows": $0.count] as [String: Any] }])
        case "missionx_review_workspace":
            guard let exact = parameter("workspace"),
                  WorkspaceStore.shared.saved.filter({ $0.name == exact }).count == 1 else {
                fail("Supply one exact saved workspace name in workspace."); return
            }
            guard readyForReview else { fail("MissionX is busy. Finish its current operation first."); return }
            Palette.shared.show(.resume(exact))
            done(["state": "review_requested", "requiresLocalConfirmation": true])
        case "missionx_focus", "missionx_minimize", "missionx_maximize", "missionx_request_close":
            guard let id = parameter("windowId"), let lease = leases[id], valid(lease) else {
                fail("Window token expired or changed. List the app windows again."); return
            }
            guard !changing, !sizing.busy, !Palette.shared.model.busy,
                  Palette.shared.model.window?.attachedSheet == nil, MissionControl.root() == nil else {
                fail("Finish the current window operation or leave Mission Control first."); return
            }
            let ref = lease.ref
            if name == "missionx_focus" {
                guard ref.app.activate() else { fail("App activation failed."); return }
                _ = ref.window.set(kAXMainAttribute, true)
                guard AXUIElementPerformAction(ref.window, kAXRaiseAction as CFString) == .success else {
                    fail("The app did not acknowledge the focus request."); return
                }
                done(["state": "focus_requested"])
            } else if name == "missionx_request_close" {
                guard readyForReview else { fail("MissionX is busy."); return }
                let operation = UUID()
                reviewID = operation
                DispatchQueue.main.asyncAfter(deadline: .now() + 10) { [weak self] in
                    guard self?.reviewID == operation else { return }
                    self?.reviewID = nil
                }
                Palette.shared.model.afterRefresh = { [weak self] in
                    guard let self, self.reviewID == operation else { return }
                    self.reviewID = nil
                    let model = Palette.shared.model
                    guard self.valid(lease), model.window?.isVisible == true,
                          model.window?.attachedSheet == nil,
                          let group = model.groups.first(where: { $0.app == ref.app && $0.windows.contains(where: { CFEqual($0.window, ref.window) }) }) else { return }
                    model.inspect(group)
                    model.close([ref], in: group, confirm: true, request: "Remote request from a connected app")
                }
                Palette.shared.show()
                done(["state": "review_requested", "requiresLocalConfirmation": true])
            } else {
                let group = AppGroup(app: ref.app, windows: [ref], locations: [:])
                sizing.groups = [group]
                sizing.selected = group.id
                sizing.resizeWindows([ref], in: group, minimize: name == "missionx_minimize")
                leases.removeValue(forKey: id)
                done(["state": "resize_requested", "completion": "List windows again to inspect the result."])
            }
        default: fail("Unknown MissionX tool.")
        }
    }

    private var readyForReview: Bool {
        !changing && !sizing.busy && !Palette.shared.model.busy && !Palette.shared.model.loading &&
        Palette.shared.model.afterRefresh == nil && Palette.shared.model.window?.attachedSheet == nil && MissionControl.root() == nil
    }
    private func valid(_ lease: Lease) -> Bool {
        let ref = lease.ref
        return lease.expires > Date() && Self.consoleAvailable && AXIsProcessTrusted() && ref.valid &&
            ref.window.title ?? "" == ref.title && ref.window.value(kAXMinimizedAttribute) as? Bool == false &&
            WindowIndex.windows(of: ref.app).contains { CFEqual($0.window, ref.window) }
    }
    private static var apps: [NSRunningApplication] {
        NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular && !$0.isTerminated && $0 != NSRunningApplication.current }
            .sorted { ($0.localizedName ?? "") < ($1.localizedName ?? "") }
    }
    private static var consoleAvailable: Bool { AwayMode.shared.console == .unlocked }
}

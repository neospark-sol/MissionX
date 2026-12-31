import SwiftUI
import AppKit

/// My Places as the window shows it. Every change is written to the file and handed to
/// the request reader at once.
@MainActor final class PlaceStore: ObservableObject {
    static let shared = PlaceStore()
    @Published private(set) var places: [AppPlace] = []
    @Published private(set) var message = ""
    private var readable = true
    /// True when the saved file could not be read, so no place is in use and none can be saved.
    var unread: Bool { !readable }

    private init() { reload() }

    /// Reads the file again. Called each time the window is shown, so a file that was
    /// repaired or moved away while MissionX was running is picked up.
    func reload() {
        let loaded = PlaceFile.load()
        places = loaded.places
        readable = loaded.readable
        AppPlaces.current = places
        message = readable ? "" : "Saved places could not be read, so none are in use and nothing new can be saved. The file has been kept as it is: \(PlaceFile.url.path). Move it away, then open My Places again."
    }

    /// Saves a place from a pasted link. Nil when it was saved, else why not.
    func add(name: String, link: String) -> String? {
        guard readable else { return message }
        switch AppPlaces.make(name: name, link: link, among: places) {
        case .failure(let problem): return problem.message
        case .success(let place): return store(places + [place])
        }
    }

    func remove(_ place: AppPlace) {
        guard readable else { return }
        message = store(places.filter { $0 != place }) ?? ""
    }

    private func store(_ changed: [AppPlace]) -> String? {
        guard PlaceFile.save(changed) else { return "The place could not be saved to the file on this Mac. Nothing changed." }
        places = AppPlaces.clean(changed)
        AppPlaces.current = places
        return nil
    }
}

@MainActor final class PlacesPanel {
    static let shared = PlacesPanel()
    private lazy var panel: NSWindow = {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: 620),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        window.title = "MissionX • My Places"
        window.isReleasedWhenClosed = false
        window.collectionBehavior = [.moveToActiveSpace]
        window.contentView = NSHostingView(rootView: PlacesView(store: .shared))
        window.contentMinSize = NSSize(width: 540, height: 480)
        window.center()
        return window
    }()
    func show() {
        PlaceStore.shared.reload()
        NSApp.activate()
        panel.makeKeyAndOrderFront(nil)
    }
}

private struct PlacesView: View {
    @ObservedObject var store: PlaceStore
    @State private var link = ""
    @State private var name = ""
    @State private var problem = ""
    @State private var removing: AppPlace?
    /// The name MissionX filled in from a link, so it can be replaced when the link changes.
    @State private var suggested = ""

    /// What the pasted link reads as, shown while it is typed. Nothing is saved by this.
    private var preview: (kind: String, address: String, dropped: [String])? {
        guard case .success(let reading) = AppLink.read(link) else { return nil }
        let place = AppPlace(name: "Place", pattern: reading.pattern, values: reading.values)
        guard let address = place.address(native: false) ?? place.address(native: true) else { return nil }
        return (place.kind, address.absoluteString, reading.dropped)
    }
    /// A Teams channel link carries the channel's name, which is a fair first guess at a name.
    private var guess: String {
        guard case .success(let reading) = AppLink.read(link), reading.pattern == "teams.channel" else { return "" }
        return reading.values["label"].flatMap(AppPlaces.name) ?? ""
    }
    private var refusal: String {
        guard !link.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, case .failure(let refusal) = AppLink.read(link) else { return "" }
        return refusal.message
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Save a place inside Teams, Slack, SharePoint or OneDrive under a name of your own. Then say or type “Open the Marketing channel in Teams”.")
                .fixedSize(horizontal: false, vertical: true)
            Text("Copy the place’s link in the app: Copy link in Teams or Slack, or the address bar for SharePoint and OneDrive. Paste it here. MissionX keeps the name and the checked parts of the link in a file on this Mac. It never reads the app, and this list is never sent to an AI model.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: 8) {
                TextField("Paste the link", text: $link).textFieldStyle(.roundedBorder)
                    .onChange(of: link) { _, _ in
                        problem = ""
                        // A name the person typed is left alone. A name filled in from the last link follows the new one.
                        if name.isEmpty || name == suggested {
                            suggested = guess
                            name = suggested
                        }
                    }
                if let preview {
                    Text("\(preview.kind). Saved as this address:").font(.callout)
                    Text(preview.address).font(.system(.caption, design: .monospaced)).textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                    if !preview.dropped.isEmpty {
                        Text("Left out of the link you pasted: \(preview.dropped.joined(separator: ", ")). Check the address above is still the place you want.")
                            .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                    Text("When you ask for this place, a panel shows the exact address and the app or browser that will open it, before anything opens.")
                        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                } else if !refusal.isEmpty {
                    Text(refusal).font(.callout).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
                }
                HStack {
                    TextField("Name, for example Marketing", text: $name).textFieldStyle(.roundedBorder)
                        .onChange(of: name) { _, _ in problem = "" }
                        .onSubmit(save)
                    Button("Save Place", action: save).buttonStyle(.borderedProminent)
                        .disabled(preview == nil || AppPlaces.name(name) == nil)
                }
                if !problem.isEmpty {
                    Text(problem).font(.callout).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
                }
            }.padding(12).background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 10))
            if !store.message.isEmpty {
                Text(store.message).font(.callout).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
            }
            if !store.unread {
                Text(store.places.count == 1 ? "1 PLACE" : "\(store.places.count) PLACES").font(.caption.bold()).foregroundStyle(.secondary)
            }
            if store.unread {
                // Not "No places yet": the places may all still be in the file.
                ContentUnavailableView("Places not loaded", systemImage: "exclamationmark.triangle",
                                       description: Text("The saved file could not be read. See the note above."))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if store.places.isEmpty {
                ContentUnavailableView("No places yet", systemImage: "link",
                                       description: Text("Paste a link above and give it a name."))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(store.places) { place in
                    HStack(alignment: .top, spacing: 10) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(place.name).font(.headline)
                            Text("\(place.kind). Say “Open \(place.name) in \(place.app?.short ?? "the app")”.")
                                .font(.callout).foregroundStyle(.secondary)
                            Text((place.address(native: false) ?? place.address(native: true))?.absoluteString ?? "")
                                .font(.system(.caption, design: .monospaced)).foregroundStyle(.secondary)
                                .lineLimit(2).truncationMode(.middle).textSelection(.enabled)
                        }
                        Spacer()
                        Button("Remove") { removing = place }
                    }.padding(.vertical, 3)
                }
            }
        }
        .padding(18).frame(minWidth: 540, minHeight: 480)
        .alert("Remove “\(removing?.name ?? "")” from My Places?", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } })) {
            Button("Remove", role: .destructive) { if let removing { store.remove(removing) }; removing = nil }
            Button("Cancel", role: .cancel) { removing = nil }
        } message: {
            Text("The place itself is not touched. Only this name and its link are removed from MissionX.")
        }
    }

    private func save() {
        guard preview != nil, AppPlaces.name(name) != nil else { return }
        if let why = store.add(name: name, link: link) { problem = why; return }
        link = ""
        name = ""
        suggested = ""
        problem = ""
    }
}

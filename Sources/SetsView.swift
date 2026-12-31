import AppKit
import SwiftUI

/// Window Sets: the saved sets on the left, and one set or the builder on the right.
struct SetsView: View {
    @ObservedObject var model: PaletteModel
    @ObservedObject private var store = WorkspaceStore.shared
    @ObservedObject private var actions = SetActions.shared
    @State private var adding = false
    @State private var project = ""
    @State private var name = ""
    @State private var chosen = Set<ElementKey>()

    private var current: SavedWorkspace? { store.saved.first { $0.id == model.selectedSet } }
    /// The open windows that can be chosen, without those already in the set being added to.
    private var windows: [WindowRef] {
        let all = model.groups.flatMap(\.windows)
        guard let current, let taken = actions.windows[current.id] else { return all }
        return all.filter { !taken.contains($0.windowKey) }
    }

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            library.frame(width: 230)
            Divider()
            Group {
                if let current, !adding { detail(current) } else { builder(current) }
            }.padding(22).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .disabled(model.busy || model.loading)
        .onAppear { actions.refresh() }
        .onChange(of: model.groups.map(\.token)) { _, _ in
            chosen.formIntersection(Set(model.groups.flatMap(\.windows).map(\.windowKey)))
            actions.refresh()
        }
        .onChange(of: model.selectedSet) { _, _ in reset() }
    }

    private func reset() {
        adding = false
        project = ""
        name = ""
        chosen.removeAll()
    }

    private func open(_ id: UUID?) {
        store.clearMessage()
        model.message = ""
        reset()
        model.selectedSet = id
    }

    // MARK: The list of sets

    private var library: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack {
                Label("Your sets", systemImage: "square.stack.3d.up.fill").font(.headline)
                Spacer()
                Button("New Set") { open(nil) }.controlSize(.small)
            }
            if store.saved.isEmpty {
                VStack(spacing: 12) {
                    Image(systemName: "rectangle.3.group").font(.system(size: 32)).foregroundStyle(.secondary)
                    Text("Save your first set").font(.callout).foregroundStyle(.secondary)
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    VStack(spacing: 9) {
                        ForEach(Array(store.saved.enumerated()), id: \.element.id) { index, set in card(set, key: actions.key(at: index)) }
                    }
                }
                if actions.canGoBack {
                    Button { actions.goBack() } label: {
                        Label("Go Back" + (actions.backKey.map { "  " + $0 } ?? ""), systemImage: "arrow.uturn.backward")
                    }.controlSize(.small)
                }
            }
        }.padding(18).frame(maxHeight: .infinity, alignment: .top)
    }

    private func card(_ set: SavedWorkspace, key: String?) -> some View {
        let active = model.selectedSet == set.id
        return VStack(alignment: .leading, spacing: 9) {
            Button { open(set.id) } label: {
                VStack(alignment: .leading, spacing: 4) {
                    Text(set.name).fontWeight(.semibold).lineLimit(2)
                    HStack {
                        Text(WindowLayout.count(set.count))
                        Spacer()
                        if let key { Text(key) }
                    }.font(.caption).foregroundStyle(.secondary)
                }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityAddTraits(active ? .isSelected : [])
            Button("Bring Forward") { actions.bringForward(set.id) }.controlSize(.small).disabled(set.count == 0)
                .accessibilityLabel("Bring \(set.name) forward")
        }.padding(12)
         .background(active ? Color.accentColor.opacity(0.18) : Color.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 12))
    }

    // MARK: One set

    private func detail(_ set: SavedWorkspace) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(set.name).font(.system(size: 24, weight: .bold)).lineLimit(2)
            HStack {
                Button("Bring Forward") { actions.bringForward(set.id) }.buttonStyle(.borderedProminent).disabled(set.count == 0)
                Button("Slide Show") { SlideShow.shared.start(set: set) }.disabled(set.count == 0)
                    .help("Look through these windows one at a time.")
                Button("Restore Layout…") { store.review(set, model: model) }.disabled(set.count == 0)
                    .help("Move and resize these windows to where they were saved. You check the list first.")
                Button("Add Windows") { store.clearMessage(); adding = true }.disabled(set.count >= SavedWorkspace.windowLimit)
                Spacer()
                Button("Rename…") { store.rename(set, model: model) }
                Button { store.delete(set, model: model) } label: { Image(systemName: "trash") }
                    .accessibilityLabel("Delete \(set.name)").help("Delete this set. Your windows stay open.")
            }
            if set.entries.isEmpty {
                ContentUnavailableView("No windows in this set", systemImage: "macwindow", description: Text("Choose Add Windows to put some in."))
            } else {
                ScrollView {
                    LazyVStack(spacing: 6) { ForEach(set.entries) { row($0, in: set) } }
                }.frame(maxHeight: .infinity)
            }
            note(store.message.isEmpty ? "Bring Forward raises these windows and leaves the others where they are. Sets stay on this Mac. Remote apps can see set names." : store.message)
        }
    }

    private func row(_ member: SetMember, in set: SavedWorkspace) -> some View {
        let app = AppFace.of(member.bundle), status = actions.status[member.id]
        let found = status == .open || status == .minimized
        let title = actions.titles[member.id] ?? (found ? "Untitled window" : app.name)
        return HStack(spacing: 10) {
            Image(nsImage: app.icon).resizable().frame(width: 29, height: 29).opacity(status == .missing ? 0.5 : 1)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).lineLimit(1).truncationMode(.middle)
                if title != app.name { Text(app.name).font(.caption).foregroundStyle(.secondary) }
            }
            Spacer(minLength: 8)
            Text(status?.label ?? "Checking…").font(.caption).foregroundStyle(found ? .primary : .secondary)
            Button { store.remove(member.id, from: set.id); actions.refresh() } label: { Image(systemName: "minus.circle") }
                .buttonStyle(.plain).foregroundStyle(.secondary)
                .accessibilityLabel("Remove \(title) from \(set.name)").help("Remove from this set. The window stays open.")
        }.padding(10).background(.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 9))
    }

    // MARK: Choosing windows

    private func builder(_ set: SavedWorkspace?) -> some View {
        let available = windows, all = model.groups.flatMap(\.windows)
        let entries = available.map { (app: $0.app.localizedName ?? "", title: $0.title) }
        let likeness = WindowLikeness(entries)
        let words = project.split(whereSeparator: \.isWhitespace).map(String.init)
        let matching = available.indices.filter { index in
            words.allSatisfy { (entries[index].app + " " + entries[index].title).localizedStandardContains($0) }
        }
        let picked = available.filter { chosen.contains($0.windowKey) }
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(set.map { "Add to \($0.name)" } ?? "New set").font(.system(size: 24, weight: .bold)).lineLimit(1)
                Spacer()
                if set != nil { Button("Cancel") { store.clearMessage(); reset() } }
            }
            Text("Choose the windows that belong together. Then one click or key brings them all to the front.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Project or app name", text: $project).textFieldStyle(.plain)
                if !project.isEmpty {
                    Button { project = "" } label: { Image(systemName: "xmark.circle.fill") }
                        .buttonStyle(.plain).accessibilityLabel("Clear project filter")
                }
                Button("Select matches") {
                    chosen.formUnion(matching.map { available[$0].windowKey })
                    if name.isEmpty { name = String(project.prefix(SavedWorkspace.nameLimit)) }
                }.disabled(words.isEmpty || matching.isEmpty)
            }.padding(10).background(.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 10))
            if project.isEmpty && name.isEmpty && chosen.isEmpty { suggestions(entries, available) }
            HStack {
                Text("\(matching.count) available · \(picked.count) selected").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("Clear selection") { chosen.removeAll() }.buttonStyle(.plain).font(.caption).disabled(chosen.isEmpty)
            }
            if matching.isEmpty {
                empty(listed: !available.isEmpty).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 6) {
                        ForEach(matching, id: \.self) { index in choice(available[index], likeness.like(index), available) }
                    }
                }.frame(maxHeight: .infinity)
            }
            if picked.contains(where: { ref in
                ref.title.isEmpty || all.contains { $0.app.bundleIdentifier == ref.app.bundleIdentifier && $0.title == ref.title && $0.windowKey != ref.windowKey }
            }) {
                note("A window with no title, or with the same title as another, is remembered only while it stays open.")
            }
            Divider()
            HStack {
                if let set {
                    Spacer()
                    Button("Add \(WindowLayout.count(picked.count))") {
                        if store.add(picked, to: set.id, model: model) { reset(); actions.refresh() }
                    }.buttonStyle(.borderedProminent).disabled(picked.isEmpty)
                } else {
                    TextField("Set name", text: $name).textFieldStyle(.roundedBorder)
                    Button("Save Set") {
                        if let id = store.save(name: name, refs: picked, model: model) { model.selectedSet = id; actions.refresh() }
                    }.buttonStyle(.borderedProminent).disabled(picked.isEmpty || name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            note(store.message.isEmpty ? "Sets stay on this Mac. Remote apps can see set names. Window titles are not saved as readable text." : store.message)
        }
    }

    @ViewBuilder private func empty(listed: Bool) -> some View {
        if model.loading {
            ProgressView("Finding windows…")
        } else if listed {
            ContentUnavailableView("No matching open windows", systemImage: "macwindow", description: Text("Try an app name, restore a minimised window, or open the project’s documents and refresh."))
        } else if model.groups.contains(where: { !$0.windows.isEmpty }) {
            ContentUnavailableView("Every open window is already in this set", systemImage: "checkmark.circle", description: Text("Open another window, then refresh."))
        } else {
            ContentUnavailableView("MissionX cannot see any windows right now", systemImage: "macwindow", description: Text("Open a window, or restore one from the Dock, then refresh (⌘R). Windows on other desktops are not listed here."))
        }
    }

    @ViewBuilder private func suggestions(_ entries: [(app: String, title: String)], _ available: [WindowRef]) -> some View {
        let ideas = WorkspaceSuggestions.groups(entries)
        if !ideas.isEmpty {
            HStack {
                Label("Across apps", systemImage: "sparkles").font(.caption).foregroundStyle(.secondary)
                ForEach(ideas, id: \.label) { idea in
                    Button("\(idea.label) · \(idea.indices.count)") {
                        project = idea.label
                        chosen = Set(idea.indices.map { available[$0].windowKey })
                        name = idea.label
                    }.lineLimit(1)
                }
            }.controlSize(.small)
        }
    }

    private func choice(_ ref: WindowRef, _ like: WindowLikeness.Group, _ available: [WindowRef]) -> some View {
        let app = ref.app.localizedName ?? "App"
        func tick(_ indices: [Int]) { chosen.formUnion(indices.map { available[$0].windowKey }) }
        return HStack(spacing: 10) {
            Toggle(isOn: Binding(get: { chosen.contains(ref.windowKey) }, set: { on in
                if on { chosen.insert(ref.windowKey) } else { chosen.remove(ref.windowKey) }
            })) {
                HStack(spacing: 10) {
                    Image(nsImage: ref.app.icon ?? NSApp.applicationIconImage).resizable().frame(width: 29, height: 29)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(ref.displayName).lineLimit(1).truncationMode(.middle)
                        Text(app).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                }
            }.toggleStyle(.checkbox).accessibilityLabel("Include \(app) window \(ref.displayName)")
            Menu("Everything like this") {
                if like.sameWords.count > 1 {
                    Button("Same words: \(like.words.prefix(3).joined(separator: ", ")) (\(like.sameWords.count))") { tick(like.sameWords) }
                }
                Button("Same app: \(app) (\(like.sameApp.count))") { tick(like.sameApp) }
                if like.both.count > max(like.sameWords.count, like.sameApp.count), like.sameWords.count > 1 {
                    Button("Both (\(like.both.count))") { tick(like.both) }
                }
                Divider()
                Button("Show as slides") { SlideShow.shared.start(similarTo: ref) }
            }.controlSize(.small).fixedSize().accessibilityLabel("Select everything like \(ref.displayName)")
        }.padding(10).background(.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 9))
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }
}

/// The name and icon of an app, open or not. Looked up once for each app.
@MainActor
private struct AppFace {
    let name: String
    let icon: NSImage
    private static var known: [String: AppFace] = [:]

    static func of(_ bundle: String) -> AppFace {
        if let face = known[bundle] { return face }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle) else {
            return AppFace(name: bundle, icon: NSApp.applicationIconImage)
        }
        let name = FileManager.default.displayName(atPath: url.path)
        let face = AppFace(name: name.hasSuffix(".app") ? String(name.dropLast(4)) : name, icon: NSWorkspace.shared.icon(forFile: url.path))
        known[bundle] = face
        return face
    }
}

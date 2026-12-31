import SwiftUI
import AppKit

struct PaletteView: View {
    @ObservedObject var model: PaletteModel
    @AppStorage("cinematicView") private var cinematic = true
    @FocusState private var searching: Bool
    private var expanded: Bool { !model.findingWork && model.inspecting != nil && model.inspecting == model.group?.id }
    private var locked: Bool { model.busy || model.loading }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            if !model.trusted {
                ContentUnavailableView {
                    Label("Allow Accessibility access", systemImage: "hand.raised")
                } description: {
                    Text("MissionX needs permission to show and close your windows.\nTurn on MissionX in System Settings, then come back here.")
                } actions: {
                    Button("Open Accessibility Settings") { WelcomeWindow.openSettings() }.buttonStyle(.borderedProminent)
                }
            } else {
                Group {
                if model.showingSpaces {
                    SetsView(model: model)
                } else if model.findingWork {
                    WorkFinder(model: model)
                } else if model.group == nil {
                    if model.loading { ProgressView("Finding windows…").frame(maxWidth: .infinity, maxHeight: .infinity) }
                    else {
                        ContentUnavailableView {
                            Label(model.query.isEmpty ? "No open windows" : "No matching apps", systemImage: "macwindow")
                        } description: {
                            Text(model.query.isEmpty ? "Open a window or restore one from the Dock." : "Try a different app name.")
                        } actions: {
                            if !model.query.isEmpty { Button("Show All Apps") { model.query = "" } }
                        }
                    }
                } else if expanded, let group = model.group {
                    WindowDetail(model: model, group: group, cinematic: true, expanded: true)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                        .background(LinearGradient(colors: [Color.indigo.opacity(0.25), Color.teal.opacity(0.09), .clear],
                                                   startPoint: .topLeading, endPoint: .bottomTrailing))
                        .transition(.opacity)
                } else if cinematic {
                    CinematicShelf(model: model)
                    Divider()
                    detail
                } else {
                    HStack(spacing: 0) {
                        appList.frame(width: 286)
                        Divider()
                        detail
                    }
                }
                }
                if model.message.contains("\n") {
                    // A list, such as the windows a slide show left open.
                    ScrollView {
                        Text(model.message).font(.callout).textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 22).padding(.vertical, 7)
                    }.frame(height: 130).background(Color.accentColor.opacity(0.10))
                } else if !model.message.isEmpty {
                    Text(model.message).font(.callout).foregroundStyle(.primary)
                        .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 22).padding(.vertical, 7)
                        .background(Color.accentColor.opacity(0.10))
                }
                if !model.showingSpaces, !model.findingWork, let group = model.group, !model.desktops.isEmpty, Desktops.canMove {
                    Divider()
                    destination(group)
                }
            }
        }
        .frame(minWidth: 848, minHeight: 674)
        .overlay(alignment: .topLeading) {
            if let drag = model.drag {
                DragIcon(group: drag.source).shadow(color: .black.opacity(0.35), radius: 8, y: 5)
                    .position(x: drag.point.x, y: drag.point.y - 18)
                    .allowsHitTesting(false).accessibilityHidden(true)
            }
        }
        .coordinateSpace(name: "palette")
        .onPreferenceChange(DesktopFrames.self) { model.dropFrames = $0 }
        .environment(\.colorScheme, (cinematic || expanded) ? .dark : (NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? .dark : .light))
        .background((cinematic || expanded) ? Color(red: 0.041, green: 0.055, blue: 0.096) : Color(nsColor: .windowBackgroundColor))
        .onChange(of: cinematic || expanded, initial: true) { _, value in
            DispatchQueue.main.async { model.window?.appearance = value ? NSAppearance(named: .darkAqua) : nil }
        }
        .onChange(of: model.selected) { _, _ in if model.query.isEmpty { searching = false } }
        .onChange(of: model.query) { _, _ in if model.inspecting == nil { model.message = "" } }
        .background {
            if model.trusted && !model.findingWork {
                Button("Find Work") { model.route(.search("")); searching = false }
                    .keyboardShortcut("f").disabled(model.busy).opacity(0).accessibilityHidden(true)
            }
            if !expanded && !model.showingSpaces && !model.findingWork && cinematic && (!searching || model.query.isEmpty) {
                HStack {
                    Button("Previous") { model.step(-1) }.keyboardShortcut(.leftArrow, modifiers: [])
                    Button("Next") { model.step(1) }.keyboardShortcut(.rightArrow, modifiers: [])
                }.opacity(0).accessibilityHidden(true)
            }
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 33, height: 33)
            ViewThatFits { Text("MissionX").font(.system(size: 18, weight: .bold)).fixedSize(); Color.clear.frame(width: 0) }
            Spacer()
            HStack(spacing: 3) {
                mode(false, title: "Grid", symbol: "square.grid.2x2.fill")
                mode(true, title: "Cinematic", symbol: "rectangle.stack.fill")
                mode(nil, title: "Find Work", symbol: "sparkle.magnifyingglass")
                mode(nil, title: "Sets", symbol: "square.stack.3d.up", sets: true)
            }.padding(3).background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 11))
            Spacer()
            if model.loading { ProgressView().controlSize(.small) }
            if expanded {
                Button { model.inspecting = nil } label: { Label("All apps", systemImage: "chevron.left") }
                    .keyboardShortcut(.cancelAction)
            } else if model.findingWork || model.showingSpaces {
                RemoteStatusLabel().foregroundStyle(.secondary)
            } else {
                HStack {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField("Find an app", text: $model.query).textFieldStyle(.plain).focused($searching)
                        .onSubmit { searching = false }
                    if !model.query.isEmpty {
                        Button { model.query = ""; searching = false } label: { Image(systemName: "xmark.circle.fill") }
                            .buttonStyle(.plain).accessibilityLabel("Clear search")
                    }
                }.padding(9).frame(width: 148).background(.primary.opacity(0.075), in: RoundedRectangle(cornerRadius: 10))
            }
            Button { FloatingAssistant.shared.toggle(voice: false) } label: {
                Image(systemName: "waveform.circle.fill").font(.system(size: 20)).foregroundStyle(Color.accentColor)
            }.buttonStyle(.plain).accessibilityLabel("Open floating assistant").help("Type to MissionX")
            Button { FloatingAssistant.shared.toggle(voice: true) } label: {
                Image(systemName: "mic.fill").frame(width: 16, height: 20)
            }.help("Speak to MissionX (⌃⌥Space or ⌃⌥V)").accessibilityLabel("Voice command")
             .disabled(locked || !model.trusted)
            Button { model.message = ""; model.refresh() } label: { Image(systemName: "arrow.clockwise") }
                .accessibilityLabel("Refresh windows").help("Refresh windows (⌘R)").keyboardShortcut("r").disabled(locked)
        }
        .padding(.horizontal, 16).padding(.vertical, 10)
        .disabled(model.busy)
    }

    private func mode(_ value: Bool?, title: String, symbol: String, sets: Bool = false) -> some View {
        let active = sets ? model.showingSpaces : !model.showingSpaces && (model.findingWork ? value == nil : value == (cinematic || expanded))
        return Button {
            model.inspecting = nil
            if let value { cinematic = value }
            model.showingSpaces = sets
            model.findingWork = !sets && value == nil
            model.message = ""
            searching = false
        } label: {
            Label(title, systemImage: symbol).font(.system(size: 13, weight: .medium))
                .padding(.horizontal, 8).frame(height: 29)
                .foregroundStyle(active ? Color.white : Color.primary)
                .background(active ? Color.accentColor : .clear, in: RoundedRectangle(cornerRadius: 8))
                .contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityAddTraits(active ? .isSelected : [])
         .disabled(value == nil && !model.trusted)
         .help(sets ? "Bring a group of windows forward together" : value == nil ? "Find windows, tabs and files (⌘F)" : title)
    }

    private var appList: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Choose an app").font(.headline).foregroundStyle(.secondary).padding(.leading, 6)
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVGrid(columns: [.init(.flexible()), .init(.flexible())], spacing: 9) {
                        ForEach(model.filtered) { group in
                            let selected = model.group?.id == group.id
                            Button { model.inspect(group) } label: {
                                VStack(spacing: 6) {
                                    Image(nsImage: group.icon).resizable().frame(width: 49, height: 49)
                                        .overlay(alignment: .topTrailing) {
                                            Text("\(group.count)").font(.system(size: 11, weight: .semibold)).foregroundStyle(.white)
                                                .padding(.horizontal, 5).frame(minWidth: 19, minHeight: 19)
                                                .background(Color.accentColor, in: Capsule()).offset(x: 10, y: -2)
                                        }
                                    Text(group.name).font(.system(size: 12, weight: .medium)).lineLimit(1).truncationMode(.middle)
                                }.frame(maxWidth: .infinity).frame(height: 91)
                                 .background(selected ? Color.accentColor.opacity(0.13) : Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 14))
                                 .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(selected ? Color.accentColor : .clear, lineWidth: 1.5))
                                 .contentShape(Rectangle())
                            }.buttonStyle(.plain).help(group.name).accessibilityLabel(group.name)
                             .accessibilityAddTraits(selected ? .isSelected : [])
                             .appDrag(group, model: model).id(group.id)
                        }
                    }.padding(2)
                }.onAppear { if let id = model.group?.id { proxy.scrollTo(id, anchor: .center) } }
            }
        }.padding(15).disabled(model.busy)
    }

    private var detail: some View {
        Group {
            if let group = model.group {
                WindowDetail(model: model, group: group, cinematic: cinematic)
            }
        }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
         .background(cinematic ? Color.white.opacity(0.03) : Color(nsColor: .textBackgroundColor).opacity(0.7))
    }

    private func destination(_ group: AppGroup) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(group.count == 1 ? "Move the \(group.name) window to…" : "Move all \(group.name) windows to…")
                    .font(.headline).lineLimit(1)
                Spacer()
                if let drag = model.drag {
                    Text(model.dropTarget(at: drag.point).map { "Release to move \(drag.source.name) to \($0.name)" } ?? "Drop \(drag.source.name) on a desktop")
                        .foregroundStyle(Color.accentColor)
                } else {
                    Text("Click a desktop or drop an app on it.").foregroundStyle(.secondary)
                }
            }
            ScrollView(.horizontal, showsIndicators: true) {
                HStack(spacing: 10) { ForEach(model.desktops) { DesktopTile(model: model, group: group, desk: $0) } }
            }.fixedSize(horizontal: false, vertical: true).dropFrame(0)
        }.padding(.horizontal, 22).padding(.vertical, 14)
    }
}

private struct WindowDetail: View {
    @ObservedObject var model: PaletteModel
    let group: AppGroup
    let cinematic: Bool
    var expanded = false
    private var layout: WindowLayout { model.layout(for: group) }
    private var occupied: [Desktops.Desktop] { model.desktops.filter { group.locations[$0.id, default: 0] > 0 } }

    private var location: String {
        if occupied.count == 1, let desk = occupied.first {
            return desk.name + (model.here?.id == desk.id ? "  ·  Here" : "")
        }
        if occupied.count > 1 { return "Across \(occupied.count) desktops" }
        return "Open windows"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                if !cinematic || expanded { Image(nsImage: group.icon).resizable().frame(width: 50, height: 50) }
                VStack(alignment: .leading, spacing: 4) {
                    Text(group.name).font(.system(size: 20, weight: .semibold)).lineLimit(1)
                    Text((group.windows.count < group.count && !group.windows.isEmpty ?
                          "\(group.windows.count) of \(group.count) listed" : WindowLayout.count(group.count)) +
                         "  ·  " + location).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                if cinematic && group.windows.count > 1 {
                    let scope = group.windows.count == group.count ? "All" : "Listed"
                    Button("Minimise \(scope)") { model.resizeWindows(group.windows, in: group, minimize: true) }
                    Button("Maximise \(scope)") { model.resizeWindows(group.windows, in: group, minimize: false) }
                }
                if let title = layout.closeTitle {
                    Button(title, role: .destructive) { model.close(group.windows, in: group, confirm: true) }
                        .controlSize(.large)
                }
                AppActionsMenu(model: model, group: group)
            }
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    if cinematic && !group.windows.isEmpty {
                        WindowReel(model: model, group: group, expanded: expanded).id(group.id)
                    }
                    if layout.offerMove && Desktops.canMove, let here = model.here {
                        movePrompt(here)
                    }
                    if group.windows.isEmpty && (!layout.offerMove || !Desktops.canMove) {
                        Label(placeholder, systemImage: "info.circle")
                            .fixedSize(horizontal: false, vertical: true).padding(.vertical, 10)
                    } else if !cinematic && !group.windows.isEmpty {
                        HStack {
                            Text("Click a title to switch windows.").foregroundStyle(.secondary)
                            Spacer()
                            if group.windows.count < group.count { Text("\(group.windows.count) of \(group.count) listed").foregroundStyle(.secondary) }
                        }
                        ForEach(group.windows, id: \.windowKey) { ref in windowRow(ref) }
                    }
                }.frame(maxWidth: .infinity, alignment: .leading).padding(.trailing, 4)
            }.id(group.id)
        }.padding(.horizontal, 23).padding(.vertical, expanded ? 16 : 10)
         .disabled(model.busy || model.loading)
    }

    private var placeholder: String {
        if !Desktops.canMove { return "Switch to the desktop above in Mission Control to manage these windows." }
        if model.here == nil { return "Choose a desktop below to move these windows, then open that desktop." }
        return "These windows are already on this desktop. Restore them from the Dock or open \(group.name), then refresh."
    }

    private func movePrompt(_ here: Desktops.Desktop) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            if occupied.count > 1 {
                ForEach(occupied) { desk in
                    HStack {
                        Label(desk.name, systemImage: "display")
                        Spacer()
                        Text(WindowLayout.count(group.locations[desk.id, default: 0])).fontWeight(.medium)
                    }
                }
            }
            if group.windows.isEmpty && layout.elsewhere == group.count {
                Text(group.count == 1 ? "This window is on another desktop" : "These windows are on another desktop")
                    .font(.system(size: 16, weight: .semibold)).fixedSize(horizontal: false, vertical: true)
            }
            Text(group.windows.isEmpty ?
                 (group.count == 1 ? "Move it to \(here.name) to see its title and close it." :
                  "Move them to \(here.name) to see their titles and close them individually or all at once.") :
                 "Move all \(group.name) windows to \(here.name) to keep them together.")
                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Button { model.bringHere(group, destination: here) } label: {
                Label(layout.bringTitle, systemImage: "arrow.down.left.square")
                    .fontWeight(.semibold).foregroundStyle(.white)
                    .padding(.horizontal, 16).padding(.vertical, 10)
                    .background(Color(red: 0.035, green: 0.37, blue: 0.88), in: RoundedRectangle(cornerRadius: 10))
                    .contentShape(Rectangle())
            }.buttonStyle(.plain)
             .accessibilityLabel(layout.bringTitle)
        }.frame(maxWidth: .infinity, alignment: .leading).padding(15)
         .background(Color.accentColor.opacity(0.10), in: RoundedRectangle(cornerRadius: 14))
    }

    private func windowRow(_ ref: WindowRef) -> some View {
        HStack(spacing: 12) {
            Button { model.focus(ref) } label: {
                HStack(spacing: 12) {
                    Image(systemName: "macwindow").foregroundStyle(.secondary)
                    Text(ref.displayName).lineLimit(2).multilineTextAlignment(.leading)
                    Spacer()
                }.frame(minHeight: 42).contentShape(Rectangle())
            }.buttonStyle(.plain).help("Switch to this window")
            Button { model.close([ref], in: group, confirm: false) } label: {
                Label("Close", systemImage: "xmark.circle.fill").foregroundStyle(.red)
            }.buttonStyle(.plain).help("Close this window").accessibilityLabel("Close \(ref.displayName)")
        }.padding(.horizontal, 14).frame(minHeight: 47)
         .background(Color.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 10))
    }
}

private struct DesktopTile: View {
    @ObservedObject var model: PaletteModel
    let group: AppGroup
    let desk: Desktops.Desktop
    private var targeted: Bool { model.drag.flatMap { model.dropTarget(at: $0.point) }?.id == desk.id }
    var body: some View {
        let parts = desk.name.components(separatedBy: " · ")
        let count = group.locations[desk.id] ?? 0
        let here = desk.id == model.here?.id
        let description = [parts.count > 1 ? parts[1] : nil, here ? "Here" : nil].compactMap { $0 }.joined(separator: " · ")
        Button { model.gather(group, to: desk) } label: {
            HStack(spacing: 10) {
                Image(systemName: here ? "display.and.arrow.down" : "display")
                    .font(.system(size: 22)).foregroundStyle(here || targeted ? Color.accentColor : .secondary)
                VStack(alignment: .leading, spacing: 4) {
                    Text(parts[0]).font(.headline)
                    if !description.isEmpty { Text(description).font(.caption).foregroundStyle(.secondary) }
                }
                Spacer(minLength: 0)
                if count > 0 {
                    Image(nsImage: group.icon).resizable().frame(width: 31, height: 31)
                        .overlay(alignment: .topTrailing) {
                            Text("\(count)").font(.system(size: 10, weight: .bold)).foregroundStyle(.white)
                                .padding(.horizontal, 4).frame(minWidth: 16, minHeight: 16)
                                .background(Color.accentColor, in: Capsule()).offset(x: 5, y: -4)
                        }
                }
            }.padding(.horizontal, 14).frame(width: 198, height: 62)
             .background(targeted || here ? Color.accentColor.opacity(0.1) : Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 12))
             .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(targeted || here ? Color.accentColor : Color.primary.opacity(0.12), lineWidth: targeted ? 2 : 1))
             .contentShape(Rectangle())
        }.accessibilityLabel("Move \(group.name) to \(desk.name)")
         .accessibilityValue(here ? "Here, \(WindowLayout.count(count))" : WindowLayout.count(count))
         .help("Move \(group.name) windows to \(desk.name)")
         .buttonStyle(.plain).disabled(model.busy || model.loading)
         .dropFrame(desk.id)
    }
}

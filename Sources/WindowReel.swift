import SwiftUI

/// The selected window remains in the same slot when it closes. When possible
/// select its original neighbour even if the app reorders the remaining windows.
struct WindowReel: View {
    @ObservedObject var model: PaletteModel
    let group: AppGroup
    let expanded: Bool
    @State private var selection: ElementKey?
    @State private var previous: [ElementKey] = []
    @AppStorage("windowPreviews") private var enabled = false
    @State private var image: (key: ElementKey, token: String, value: NSImage)?
    @State private var unavailable = false
    @State private var asked = false

    private var keys: [ElementKey] { group.windows.map(\.windowKey) }

    var body: some View {
        let windows = group.windows
        let index = selection.flatMap { keys.firstIndex(of: $0) } ?? 0
        if windows.indices.contains(index) {
            let ref = windows[index]
            HStack(spacing: 16) {
                VStack(spacing: 9) {
                    preview(ref)
                    ViewThatFits(in: .horizontal) {
                        controls(ref, index, windows, wide: true)
                        controls(ref, index, windows, wide: false)
                    }
                }.frame(minWidth: 410, maxWidth: .infinity)
                VStack(alignment: .leading, spacing: 7) {
                    HStack {
                        Text("Choose a window").font(.headline)
                        Spacer()
                        if enabled {
                            Button("Hide previews") { enabled = false; image = nil }.controlSize(.small)
                        }
                    }
                    ScrollViewReader { proxy in
                        ScrollView {
                            VStack(spacing: 6) {
                                ForEach(windows, id: \.windowKey) { row in
                                    let selected = row.windowKey == ref.windowKey
                                    HStack(spacing: 5) {
                                        Button { selection = row.windowKey } label: {
                                            HStack {
                                                Image(systemName: selected ? "eye.fill" : "macwindow")
                                                Text(row.displayName).lineLimit(2).truncationMode(.middle)
                                                    .multilineTextAlignment(.leading)
                                                Spacer(minLength: 0)
                                            }.frame(maxWidth: .infinity, minHeight: 40).contentShape(Rectangle())
                                        }.buttonStyle(.plain).help(row.displayName)
                                         .accessibilityLabel("Preview \(row.displayName)")
                                         .accessibilityAddTraits(selected ? .isSelected : [])
                                        Button { model.close([row], in: group, confirm: false) } label: {
                                            Image(systemName: "xmark.circle.fill").font(.system(size: 18)).foregroundStyle(.red)
                                                .frame(width: 30, height: 32).contentShape(Rectangle())
                                        }.buttonStyle(.plain).accessibilityLabel("Close \(row.displayName)").help("Close \(row.displayName)")
                                    }.padding(.leading, 12).padding(.trailing, 4).padding(.vertical, 3)
                                     .background(selected ? Color.accentColor.opacity(0.28) : .white.opacity(0.055), in: RoundedRectangle(cornerRadius: 9))
                                     .id(row.windowKey)
                                }
                            }
                        }.onChange(of: ref.windowKey) { _, key in proxy.scrollTo(key, anchor: .center) }
                    }
                }.frame(width: expanded ? 290 : 337)
            }.frame(height: expanded ? 337 : 194)
             .onChange(of: keys, initial: true) { _, now in
                selection = WindowSequence.next(selected: selection, before: previous, after: now)
                previous = now
             }
        }
    }

    private func controls(_ ref: WindowRef, _ index: Int, _ windows: [WindowRef], wide: Bool) -> some View {
        HStack(spacing: 8) {
            Button { step(index, -1) } label: { Image(systemName: "chevron.left") }
                .disabled(windows.count < 2).accessibilityLabel("Previous window")
            Text("\(index + 1) / \(windows.count)").monospacedDigit().font(.callout)
            Button { step(index, 1) } label: { Image(systemName: "chevron.right") }
                .disabled(windows.count < 2).accessibilityLabel("Next window")
            Spacer()
            Button { model.resizeWindows([ref], in: group, minimize: true) } label: {
                Image(systemName: "minus.circle.fill").foregroundStyle(.yellow)
            }.accessibilityLabel("Minimise selected window").help("Minimise")
            Button { model.resizeWindows([ref], in: group, minimize: false) } label: {
                Image(systemName: "arrow.up.left.and.arrow.down.right.circle.fill").foregroundStyle(.green)
            }.accessibilityLabel("Maximise selected window").help("Maximise to fit the desktop")
            Button("Switch") { model.focus(ref) }
            Button { SlideShow.shared.start(similarTo: ref) } label: {
                if wide { Text("Similar Slides") } else { Image(systemName: "play.rectangle.on.rectangle") }
            }.accessibilityLabel("Similar Slides").help("Show this window and similar ones as slides")
            Button { model.close([ref], in: group, confirm: false) } label: {
                Label("Close", systemImage: "xmark.circle.fill")
            }.buttonStyle(.borderedProminent).tint(.red).help("Close this window and show the next")
             .accessibilityLabel("Close selected window \(ref.displayName)")
        }
    }

    private func step(_ index: Int, _ amount: Int) {
        if let next = CarouselIndex.next(index, by: amount, count: keys.count) { selection = keys[next] }
    }

    private func preview(_ ref: WindowRef) -> some View {
        ZStack {
            Color.black.opacity(0.45)
            if let image, enabled, image.key == ref.windowKey, image.token == group.token {
                Image(nsImage: image.value).resizable().scaledToFit().padding(4)
            } else {
                VStack(spacing: 6) {
                    Image(nsImage: group.icon).resizable().frame(width: 48, height: 48)
                    Text(ref.displayName).fontWeight(.medium).lineLimit(2).multilineTextAlignment(.center)
                    if !enabled {
                        Button(asked ? "Check preview access" : "Enable previews") {
                            if WindowPreview.authorized || (!asked && WindowPreview.requestAccess()) {
                                enabled = true
                            } else { asked = true }
                        }
                        Text(asked ? "Allow MissionX in Screen & System Audio Recording, then reopen the app." :
                             "Uses Screen Recording permission for this window.")
                            .font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center).lineLimit(2)
                    } else if unavailable {
                        Text("Preview unavailable for this window").font(.caption).foregroundStyle(.secondary)
                    } else { ProgressView().controlSize(.small) }
                }.padding(.horizontal, 12)
            }
        }.clipShape(RoundedRectangle(cornerRadius: 12))
         .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(.white.opacity(0.16)))
         .task(id: PreviewKey(token: group.token, window: ref.windowKey, enabled: enabled)) {
            image = nil
            unavailable = false
            guard enabled else { return }
            let result = await WindowPreview.image(for: ref)
            guard !Task.isCancelled else { return }
            image = result.map { (ref.windowKey, group.token, $0) }
            unavailable = result == nil
         }
         .onDisappear { image = nil }
    }

    private struct PreviewKey: Equatable {
        let token: String
        let window: ElementKey
        let enabled: Bool
    }
}

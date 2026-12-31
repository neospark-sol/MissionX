import AppKit
import SwiftUI

/// Owner choices for what a connected chat may do beyond the basics.
/// Anything that sends screen content or changes the network starts off.
enum RemoteOptions {
    static var banner: Bool {
        get { UserDefaults.standard.object(forKey: "remoteBanner") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "remoteBanner") }
    }
    static var warpControl: Bool {
        get { UserDefaults.standard.bool(forKey: "remoteWarpControl") }
        set { UserDefaults.standard.set(newValue, forKey: "remoteWarpControl") }
    }
    static var screenshots: Bool {
        get { UserDefaults.standard.bool(forKey: "remoteScreenshots") }
        set { UserDefaults.standard.set(newValue, forKey: "remoteScreenshots") }
    }
    static var advanced: Bool {
        get { UserDefaults.standard.bool(forKey: "remoteAdvanced") }
        set { UserDefaults.standard.set(newValue, forKey: "remoteAdvanced") }
    }
    /// App Control and the bundle ids it may be used in. Both are set only at this Mac.
    static var appControl: Bool {
        get { UserDefaults.standard.bool(forKey: "remoteAppControl") }
        set { UserDefaults.standard.set(newValue, forKey: "remoteAppControl") }
    }
    static var controlApps: Set<String> {
        get { Set(UserDefaults.standard.stringArray(forKey: "remoteControlApps") ?? []) }
        set { UserDefaults.standard.set(newValue.sorted(), forKey: "remoteControlApps") }
    }
}

/// A small notice on the Mac for each order a chat sends, and for each set brought
/// forward: what was asked and how it ended. It never takes focus or clicks, and it hides by itself.
@MainActor
final class OrderBanner: ObservableObject {
    static let shared = OrderBanner()
    @Published var source = ""
    @Published var order = ""
    @Published var outcome = ""
    @Published var failed = false
    @Published var symbol = "bubble.left.and.text.bubble.right"
    private var panel: NSPanel?
    private var generation = 0

    func show(order: String, outcome: String, failed: Bool, symbol: String = "bubble.left.and.text.bubble.right",
              source: String = "From your chat") {
        self.source = source
        self.order = String(order.prefix(160))
        self.outcome = String(outcome.prefix(240))
        self.failed = failed
        self.symbol = symbol
        if panel == nil {
            let win = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 370, height: 96), styleMask: [.borderless, .nonactivatingPanel],
                              backing: .buffered, defer: false)
            win.level = .floating
            win.hidesOnDeactivate = false
            win.ignoresMouseEvents = true
            win.backgroundColor = .clear
            win.isOpaque = false
            win.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            win.contentView = NSHostingView(rootView: BannerView(model: self))
            panel = win
        }
        // Below the screen-task panel, which uses the same corner.
        let bounds = NSScreen.main?.visibleFrame ?? .zero
        panel?.setFrameTopLeftPoint(NSPoint(x: bounds.maxX - 390, y: bounds.maxY - 190))
        panel?.orderFrontRegardless()
        generation += 1
        let current = generation
        DispatchQueue.main.asyncAfter(deadline: .now() + 6) { [weak self] in
            guard let self, self.generation == current else { return }
            self.panel?.orderOut(nil)
        }
    }
}

private struct BannerView: View {
    @ObservedObject var model: OrderBanner
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Image(systemName: model.symbol).foregroundStyle(.cyan)
                Text(model.source).font(.caption).foregroundStyle(.secondary)
                Spacer()
            }
            Text(model.order).font(.headline).lineLimit(1).truncationMode(.tail)
            Text(model.outcome).font(.callout).foregroundStyle(model.failed ? .orange : .primary).lineLimit(2)
            Spacer(minLength: 0)
        }.padding(14).frame(width: 370, height: 96).background(.ultraThickMaterial, in: RoundedRectangle(cornerRadius: 16))
            .environment(\.colorScheme, .dark)
    }
}

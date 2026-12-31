import AppKit
import SwiftUI

/// Shows for the whole of an App Control run which app a chat is controlling, with Stop. When a step
/// needs approval it grows to show that one step. It never takes the focus from the controlled app.
@MainActor final class ControlBanner: ObservableObject {
    static let shared = ControlBanner()
    struct Question { let step: UUID, what: String, reason: String }
    @Published private(set) var app = ""
    @Published private(set) var left = 0
    @Published private(set) var question: Question?
    private var panel: NSPanel?
    /// The controlled window and the target of a waiting step, in Accessibility coordinates.
    private var window: CGRect?, target: CGRect?

    func begin(_ app: String, left: Int, window: CGRect?) {
        self.app = app
        self.left = left
        self.window = window
        question = nil
        target = nil
        if panel == nil {
            let new = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            new.level = .floating
            new.hidesOnDeactivate = false
            new.becomesKeyOnlyIfNeeded = true
            new.backgroundColor = .clear
            new.isOpaque = false
            new.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            new.contentView = NSHostingView(rootView: ControlBannerView(model: self))
            panel = new
        }
        place()
        panel?.orderFrontRegardless()
    }
    func update(left: Int, window: CGRect?) {
        self.left = left
        guard let window, window != self.window else { return }
        self.window = window
        // A question stays where it is, so that its buttons do not move under the pointer.
        if question == nil { place() }
    }
    func ask(_ step: UUID, _ what: String, _ reason: String, window: CGRect, avoid: CGRect?) {
        question = Question(step: step, what: what + " in " + app, reason: reason)
        self.window = window
        target = avoid
        place()
        panel?.orderFrontRegardless()
    }
    func calm() {
        question = nil
        target = nil
        place()
    }
    func hide() {
        question = nil
        panel?.orderOut(nil)
    }

    /// The first place at the edge of the screen that leaves the window's title bar and the target clear.
    private func place() {
        guard let panel else { return }
        let size = CGSize(width: 440, height: question == nil ? 60 : 190), gap = CGFloat(10)
        let frame = window.map(cocoaRect)
        let screen = (frame.flatMap { frame in NSScreen.screens.max { $0.frame.intersection(frame).area < $1.frame.intersection(frame).area } } ?? NSScreen.main)?.visibleFrame ?? .zero
        let top = screen.maxY - size.height - gap, bottom = screen.minY + gap
        let middle = screen.midX - size.width / 2, right = screen.maxX - size.width - gap, left = screen.minX + gap
        let places = [(middle, top), (right, top), (left, top), (middle, bottom), (right, bottom), (left, bottom)].map { CGRect(origin: CGPoint(x: $0.0, y: $0.1), size: size) }
        let title = frame.map { CGRect(x: $0.minX, y: $0.maxY - 52, width: $0.width, height: 52) }, spot = target.map(cocoaRect)
        func clear(_ place: CGRect) -> Bool { title.map(place.intersects) != true && spot.map(place.intersects) != true }
        panel.setFrame(places.first(where: clear) ?? places.first { spot.map($0.intersects) != true } ?? places[0], display: true)
    }
}

private extension CGRect { var area: CGFloat { isNull ? 0 : width * height } }

private struct ControlBannerView: View {
    @ObservedObject var model: ControlBanner
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Image(systemName: "cursorarrow.rays").foregroundStyle(.orange)
                VStack(alignment: .leading, spacing: 1) {
                    Text("A chat is controlling \(model.app)").font(.headline).lineLimit(1)
                    Text("\(ControlPolicy.steps - model.left) of \(ControlPolicy.steps) steps used").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Button("Stop") { AppControl.shared.end("Stopped on the Mac.") }
            }
            if let question = model.question {
                Divider()
                Text(question.what).fontWeight(.semibold).lineLimit(3).help(question.what)
                Text(question.reason).font(.callout).foregroundStyle(.orange).lineLimit(2)
                Spacer(minLength: 0)
                HStack {
                    Button("Refuse") { AppControl.shared.refuse(question.step) }
                    Spacer()
                    Button("Press once") { AppControl.shared.approve(question.step) }.buttonStyle(.borderedProminent)
                }
            }
        }.padding(12).frame(width: 440, height: model.question == nil ? 60 : 190).background(.ultraThickMaterial, in: RoundedRectangle(cornerRadius: 16))
            .environment(\.colorScheme, .dark)
    }
}

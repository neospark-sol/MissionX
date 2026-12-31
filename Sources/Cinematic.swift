import AppKit
import SwiftUI

/// A perspective shelf made of app icons, with no access to screen contents.
struct CinematicShelf: View {
    @ObservedObject var model: PaletteModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovered: pid_t?

    var body: some View {
        let apps = model.filtered
        let index = apps.firstIndex { $0.id == model.group?.id } ?? 0
        GeometryReader { geo in
            let spacing = min(140, geo.size.width * 0.136)
            ZStack {
                StageLights()
                ForEach(Array(apps.enumerated()), id: \.element.id) { i, group in
                    let delta = CarouselIndex.offset(i, from: index, count: apps.count)
                    if abs(delta) <= 3 {
                        let x = CGFloat(delta) * spacing + (delta == 0 ? 0 : delta < 0 ? -10 : 10)
                        let distance = abs(CGFloat(delta))
                        let angle = delta == 0 ? 0.0 : (delta < 0 ? 1.0 : -1.0) * (37 + 4 * Double(distance))
                        Button {
                            model.inspect(group)
                        } label: {
                            FilmTile(group: group, selected: delta == 0, hover: hovered == group.id)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Select \(group.name), \(WindowLayout.count(group.count))")
                        .accessibilityAddTraits(delta == 0 ? .isSelected : [])
                        .onHover { active in
                            if active { hovered = group.id } else if hovered == group.id { hovered = nil }
                        }
                        .appDrag(group, model: model)
                        .rotation3DEffect(.degrees(angle), axis: (x: 0, y: 1, z: 0), perspective: 0.62)
                        .scaleEffect(1 - distance * 0.095)
                        .opacity(max(0.42, 1 - Double(distance) * 0.17))
                        .offset(x: x, y: -9 + distance * 3)
                        .zIndex(4 - Double(distance))
                        .transition(.opacity)
                    }
                }
                if apps.count > 1 {
                    HStack {
                        arrow("chevron.left", "Previous app", -1)
                        Spacer()
                        arrow("chevron.right", "Next app", 1)
                    }.padding(.horizontal, 18).zIndex(10)
                    VStack {
                        Spacer()
                        Text("\(index + 1) of \(apps.count) apps")
                            .font(.system(size: 11, weight: .medium).monospacedDigit())
                            .foregroundStyle(Color.white.opacity(0.8))
                    }.padding(.bottom, 9).allowsHitTesting(false).zIndex(10)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .clipped()
            .contentShape(Rectangle())
            .background(HorizontalScroll(step: model.step))
            .animation(reduceMotion ? nil : .spring(response: 0.42, dampingFraction: 0.86), value: model.group?.id)
        }
        .frame(height: 208)
        .disabled(model.busy)
    }

    private func arrow(_ symbol: String, _ title: String, _ direction: Int) -> some View {
        Button { model.step(direction) } label: {
            Image(systemName: symbol).font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.white).frame(width: 38, height: 38)
                .background(.black.opacity(0.6), in: Circle())
                .overlay(Circle().strokeBorder(.white.opacity(0.36)))
        }.buttonStyle(.plain).accessibilityLabel(title).help(title)
    }
}

struct DragIcon: View {
    let group: AppGroup
    var body: some View {
        Image(nsImage: group.icon).resizable().frame(width: 60, height: 60)
    }
}

private struct FilmTile: View {
    let group: AppGroup
    let selected: Bool
    let hover: Bool
    private let shape = RoundedRectangle(cornerRadius: 23, style: .continuous)
    var body: some View {
        let rim = selected ? Color.cyan : .white.opacity(hover ? 0.85 : 0.38)
        VStack(spacing: 3) {
            Image(nsImage: group.icon).resizable().interpolation(.high)
                .frame(width: 97, height: 97)
                .shadow(color: .black.opacity(0.42), radius: 8, y: 9)
            Text(group.name).font(.system(size: 15, weight: .semibold))
                .lineLimit(1).truncationMode(.middle).foregroundStyle(.white)
            Text(WindowLayout.count(group.count)).font(.system(size: 12, weight: .medium))
                .foregroundStyle(selected ? Color.cyan : .white.opacity(0.8))
        }
        .padding(.horizontal, 11)
        .frame(width: 175, height: 168)
        .background {
            ZStack {
                shape.fill(Color(red: 0.08, green: 0.11, blue: 0.19)).offset(y: 4)
                shape.fill(LinearGradient(colors: selected ?
                    [Color(red: 0.17, green: 0.35, blue: 0.50), Color(red: 0.055, green: 0.1, blue: 0.19)] :
                    [Color(red: 0.24, green: 0.26, blue: 0.40), Color(red: 0.07, green: 0.08, blue: 0.15)],
                    startPoint: .topLeading, endPoint: .bottomTrailing))
                shape.fill(LinearGradient(colors: [.white.opacity(0.14), .clear, .clear],
                    startPoint: .top, endPoint: .bottom))
                shape.strokeBorder(rim, lineWidth: selected ? 1.7 : 1)
            }
        }
        .contentShape(shape)
        .shadow(color: selected ? .cyan.opacity(0.34) : .black.opacity(0.52), radius: selected ? 16 : 9, y: 6)
        .offset(y: hover ? -3 : 0)
    }
}

private struct StageLights: View {
    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            ZStack {
                Color(red: 0.021, green: 0.034, blue: 0.078)
                RadialGradient(colors: [Color.indigo.opacity(0.55), .clear], center: .init(x: 0.20, y: 0.68),
                               startRadius: 0, endRadius: w * 0.45)
                RadialGradient(colors: [Color.teal.opacity(0.38), .clear], center: .init(x: 0.82, y: 0.5),
                               startRadius: 0, endRadius: w * 0.43)
                Canvas { ctx, size in
                    let horizon = size.height * 0.76
                    for n in -13...13 {
                        var ray = Path()
                        ray.move(to: CGPoint(x: w / 2 + CGFloat(n) * w / 22, y: horizon))
                        ray.addLine(to: CGPoint(x: w / 2 + CGFloat(n) * w / 8, y: h))
                        ctx.stroke(ray, with: .color(.white.opacity(0.075)), lineWidth: 0.75)
                    }
                    for dy in [0.0, 0.07, 0.23, 0.52, 0.98] {
                        let y = horizon + (h - horizon) * dy
                        ctx.fill(Path(CGRect(x: 0, y: y, width: w, height: 0.7)), with: .color(.white.opacity(0.07)))
                    }
                }
                Ellipse().fill(Color.cyan.opacity(0.27)).frame(width: w * 0.31, height: 14)
                    .blur(radius: 12).offset(y: h * 0.35)
            }
        }.allowsHitTesting(false)
    }
}

/// Horizontal trackpad swipes change the selected app. Vertical scrolling remains
/// available for the window list. Stop handling events when the shelf disappears.
private struct HorizontalScroll: NSViewRepresentable {
    let step: (Int) -> Void
    func makeNSView(context: Context) -> ScrollSurface { ScrollSurface(step) }
    func updateNSView(_ view: ScrollSurface, context: Context) { view.step = step }
    static func dismantleNSView(_ view: ScrollSurface, coordinator: ()) { view.stop() }

    final class ScrollSurface: NSView {
        var step: (Int) -> Void
        var monitor: Any?
        var sum: CGFloat = 0
        var last: TimeInterval = 0
        init(_ step: @escaping (Int) -> Void) {
            self.step = step
            super.init(frame: .zero)
            monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
                guard let self, let window = self.window, event.window === window, window.isKeyWindow,
                      self.bounds.contains(self.convert(event.locationInWindow, from: nil)),
                      abs(event.scrollingDeltaX) > abs(event.scrollingDeltaY) else { return event }
                guard event.momentumPhase.isEmpty else { return nil }
                if event.phase == .began || event.timestamp - self.last > 0.3 { self.sum = 0 }
                self.last = event.timestamp
                self.sum += event.scrollingDeltaX
                if abs(self.sum) > 65 || !event.hasPreciseScrollingDeltas {
                    self.step(self.sum < 0 ? 1 : -1)
                    self.sum = 0
                }
                return nil
            }
        }
        required init?(coder: NSCoder) { fatalError() }
        func stop() { if let monitor { NSEvent.removeMonitor(monitor) }; monitor = nil }
    }
}

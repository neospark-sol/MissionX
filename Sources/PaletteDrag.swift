import SwiftUI

struct DesktopFrames: PreferenceKey {
    static var defaultValue: [UInt64: CGRect] = [:]
    static func reduce(value: inout [UInt64: CGRect], nextValue: () -> [UInt64: CGRect]) {
        value.merge(nextValue()) { _, latest in latest }
    }
}

struct AppDrag {
    let source: AppGroup
    let point: CGPoint
}

extension PaletteModel {
    func dropTarget(at point: CGPoint) -> Desktops.Desktop? {
        // Only accept the portion visible inside the horizontal desktop scroller.
        guard let viewport = dropFrames[0], viewport.contains(point) else { return nil }
        return desktops.first { dropFrames[$0.id]?.contains(point) == true }
    }
}

extension View {
    func dropFrame(_ id: UInt64) -> some View {
        background(GeometryReader { geo in
            Color.clear.preference(key: DesktopFrames.self, value: [id: geo.frame(in: .named("palette"))])
        })
    }
    func appDrag(_ group: AppGroup, model: PaletteModel) -> some View {
        modifier(AppDragGesture(group: group, model: model))
    }
}

private struct AppDragGesture: ViewModifier {
    let group: AppGroup
    let model: PaletteModel
    @GestureState private var active = false
    func body(content: Content) -> some View {
        content.highPriorityGesture(
            DragGesture(minimumDistance: 6, coordinateSpace: .named("palette"))
                .updating($active) { _, active, _ in active = true }
                .onChanged { gesture in
                    guard !model.busy, !model.loading, Desktops.canMove else { return }
                    let source = model.drag?.source ?? group
                    model.drag = AppDrag(source: source, point: gesture.location)
                }
                .onEnded { gesture in
                    defer { model.drag = nil }
                    guard let source = model.drag?.source, source.token == group.token,
                          let target = model.dropTarget(at: gesture.location) else { return }
                    model.gather(source, to: target)
                }
        ).onChange(of: active) { _, active in
            if !active, model.drag?.source.token == group.token { model.drag = nil }
        }
    }
}

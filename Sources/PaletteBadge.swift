import Cocoa
import SwiftUI

final class PaletteBadge: NSPanel {
    private(set) var hitRect = CGRect.zero
    init(screen: NSScreen) {
        let rect = NSRect(x: screen.frame.midX - 88, y: screen.visibleFrame.minY + 15, width: 176, height: 42)
        super.init(contentRect: rect, styleMask: [.nonactivatingPanel, .borderless], backing: .buffered, defer: false)
        hitRect = cocoaRect(rect)
        isOpaque = false
        backgroundColor = .clear
        hidesOnDeactivate = false
        ignoresMouseEvents = true
        level = .init(rawValue: Int(CGWindowLevelForKey(.assistiveTechHighWindow)) + 1)
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        contentView = NSHostingView(rootView:
            HStack(spacing: 10) {
                Image(systemName: "square.grid.2x2.fill").foregroundStyle(.cyan)
                Text("Apps").font(.system(size: 15, weight: .semibold))
                Text("⌃⌥X").font(.system(size: 13, weight: .medium)).padding(.horizontal, 7).padding(.vertical, 3)
                    .background(.white.opacity(0.15), in: RoundedRectangle(cornerRadius: 6))
            }.foregroundStyle(.white).frame(width: 176, height: 42)
            .background(Color(red: 0.07, green: 0.10, blue: 0.18).opacity(0.96), in: Capsule())
            .overlay(Capsule().strokeBorder(.white.opacity(0.35))))
        setFrame(rect, display: true)
    }
}

import Foundation
import CoreGraphics

/// What matching needs to know about a window, with no accessibility objects involved so the rules
/// can be tested on their own. `liveTitle` is re-read at match time; `title` was cached when
/// Mission Control opened, and the two differ for windows whose title changes (a terminal spinner,
/// a document marked edited).
struct WindowCandidate {
    let title: String
    let liveTitle: String
    let appName: String
    let size: CGSize

    init(title: String, liveTitle: String? = nil, appName: String = "", size: CGSize = .zero) {
        self.title = title
        self.liveTitle = liveTitle ?? title
        self.appName = appName
        self.size = size
    }
}

enum WindowMatching {
    /// Mission Control labels a thumbnail with the window's title, or the app's name when a window has
    /// none. Returns the index of the best candidate, or nil when nothing plausibly matches.
    ///
    static func bestMatch(label: String, thumbnailAspect: CGFloat, in candidates: [WindowCandidate]) -> Int? {
        guard !label.isEmpty, label != "…" else { return nil }
        let matches = candidates.indices.filter {
            let candidate = candidates[$0]
            let title = candidate.liveTitle
            return title == label || (title.isEmpty && candidate.appName == label) ||
                matchesElided(label: label, title: title) ||
                [" – ", " — ", " - "].contains { title.hasPrefix(label + $0) }
        }
        // Similar dimensions or a cached title alone are insufficient evidence for a close.
        guard matches.count == 1, let index = matches.first else { return nil }
        let size = candidates[index].size
        guard size.height > 0, thumbnailAspect > 0,
              abs(size.width / size.height / thumbnailAspect - 1) < 0.12 else { return nil }
        return index
    }

    /// True when `title` could have been shortened into `label` by replacing its middle with "…".
    /// The tail is searched for rather than anchored at the end, because window titles often carry a
    /// suffix the thumbnail drops, such as " - Brave".
    static func matchesElided(label: String, title: String) -> Bool {
        let parts = label.components(separatedBy: "…")
        guard parts.count == 2, !title.isEmpty else { return false }
        let head = parts[0], tail = parts[1]
        guard title.count > label.count - 1 else { return false } // a shortened title is longer than its label
        guard head.isEmpty || title.hasPrefix(head) else { return false }
        guard !tail.isEmpty else { return true }
        // The tail has to come after the head, not overlap it.
        return title.dropFirst(head.count).contains(tail)
    }
}

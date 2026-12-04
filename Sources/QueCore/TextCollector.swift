// Que
// Copyright (c) 2026 Spandan Mahajan. https://github.com/spandanmahajan-rgb/que
// Licensed under the PolyForm Noncommercial License 1.0.0 (see LICENSE). Commercial use is not permitted.

import Foundation

/// Spots text copied with ⌘C twice (hold ⌘, tap C twice). A single ⌘C is an ordinary copy and is ignored.
/// Measured 2026-12-04 in TextEdit and Chrome: a double tap is 0.16–0.32 s apart; separate copies 4 s or more.
public final class TextCollector {
    private let doubleCopyWindow: TimeInterval = 0.6
    private var lastCopy: (text: String, at: TimeInterval)?
    private var lastAdded: (text: String, at: TimeInterval)?

    public init() {}

    /// Call once per clipboard change with its plain text (nil for anything else). True when this copy should
    /// join Que's text.
    public func isDoubleCopy(text: String?, at now: TimeInterval) -> Bool {
        guard let text = text, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            lastCopy = nil
            return false
        }
        defer { lastCopy = (text, now) }
        guard let previous = lastCopy, previous.text == text, now - previous.at <= doubleCopyWindow else { return false }
        // A third quick tap is the same double copy, not another bit.
        if let added = lastAdded, added.text == text, now - added.at <= doubleCopyWindow {
            lastAdded = (text, now)
            return false
        }
        lastAdded = (text, now)
        return true
    }
}

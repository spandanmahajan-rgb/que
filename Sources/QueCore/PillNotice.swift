// Que
// Copyright (c) 2026 Spandan Mahajan. https://github.com/spandanmahajan-rgb/que
// Licensed under the PolyForm Noncommercial License 1.0.0 (see LICENSE). Commercial use is not permitted.

import AppKit

/// A short message shown *inside* the pill. The pill grows to fit it, then shrinks back to the count.
///
/// Every message the pill gives the user goes through this one type: show it with `CursorHUDPanel.show(_:)`.
/// Wording lives in the catalogue at the bottom of this file so the voice stays consistent (sentence case,
/// says what happened and what to do next, no apologies).
public struct PillNotice {
    public enum Tone {
        case neutral, success, warning, error, update

        /// The pill's status dot takes this colour while the notice is showing.
        var dotColor: NSColor {
            switch self {
            case .neutral: return NSColor(white: 0.85, alpha: 1.0)
            case .success: return NSColor(red: 0.20, green: 0.85, blue: 0.40, alpha: 1.0)   // the pill's usual emerald
            case .warning: return .systemOrange
            case .error: return .systemRed
            case .update: return .systemBlue   // matches the blue menu bar icon
            }
        }
    }

    /// First line, always shown.
    public let message: String
    /// Optional second line in a quieter style (the "what to do next" part).
    public let detail: String?
    public let tone: Tone
    /// Seconds before the notice leaves on its own; `nil` keeps it until it is replaced or dismissed.
    /// The timer pauses while Que is snapped by ⌃⌃, so a notice can't vanish while you're reaching for it.
    public let duration: TimeInterval?
    /// Runs on a click on the snapped (⌃⌃) pill while the notice is showing.
    public let primaryAction: (() -> Void)?
    /// Runs on click and hold on the snapped pill while the notice is showing (or a click when there's no primary action).
    public let alternateAction: (() -> Void)?

    public init(
        _ message: String,
        detail: String? = nil,
        tone: Tone = .neutral,
        duration: TimeInterval? = 3.0,
        primaryAction: (() -> Void)? = nil,
        alternateAction: (() -> Void)? = nil
    ) {
        self.message = message
        self.detail = detail
        self.tone = tone
        self.duration = duration
        self.primaryAction = primaryAction
        self.alternateAction = alternateAction
    }

    var hasActions: Bool { primaryAction != nil || alternateAction != nil }

    /// What VoiceOver announces.
    var spokenText: String { [message, detail].compactMap { $0 }.joined(separator: ". ") }
}

// MARK: - Catalogue

public extension PillNotice {

    /// Pinterest answered HTTP 429. Says plainly that *the limit* was hit, and when to try again.
    /// `partial` reports how far a board download got before the limit (e.g. "Added 12 of 48").
    static func pinterestRateLimited(retryAfter: TimeInterval?,
                                     partial: (done: Int, total: Int, verb: String)? = nil) -> PillNotice {
        let wait: String
        if let seconds = retryAfter, seconds > 0 {
            let minutes = Int((seconds / 60).rounded(.up))
            wait = minutes <= 1 ? "Try again in about a minute." : "Try again in about \(minutes) minutes."
        } else {
            wait = partial == nil ? "Wait a few minutes, then copy the link again." : "Wait a few minutes, then retry."
        }
        let detail = partial.map { "\($0.verb) \($0.done) of \($0.total). \(wait)" } ?? wait
        return PillNotice("Pinterest is limiting requests", detail: detail, tone: .warning, duration: 7)
    }

    /// Logged-out requests can't tell a secret board from a deleted one: Pinterest answers "not found" for both.
    static func boardNotFound() -> PillNotice {
        PillNotice("Board not found", detail: "It's secret or deleted. Try a public board.",
                   tone: .error, duration: 5)
    }

    /// Public board, private profile: Pinterest hides it from logged-out visitors (which CursorDeck always is).
    static func boardOnPrivateProfile() -> PillNotice {
        PillNotice("This board is on a private profile",
                   detail: "Only boards on public profiles can be added.", tone: .error, duration: 6)
    }

    static func boardEmpty(name: String) -> PillNotice {
        PillNotice("“\(name)” has no pins to add", tone: .neutral, duration: 3)
    }

    static func pinterestUnreachable() -> PillNotice {
        PillNotice("Couldn't reach Pinterest", detail: "Check your connection, then copy the link again.",
                   tone: .error, duration: 5)
    }

    static func pinterestUnexpected() -> PillNotice {
        PillNotice("Pinterest sent something unexpected", detail: "Try copying the link again.",
                   tone: .error, duration: 5)
    }

    /// The board offer: nothing is fetched into the deck until the user acts on it.
    static func boardOffer(name: String, pinCount: Int, cap: Int,
                           addAll: @escaping () -> Void, choose: @escaping () -> Void) -> PillNotice {
        let pins = pinCount == 1 ? "1 pin" : "\(pinCount) pins"
        let addHint = pinCount > cap ? "hold for first \(cap)" : "hold to add all"
        // A click (after ⌃⌃) opens the picker, as it opens the preview of what's in Que; holding the click adds the batch.
        return PillNotice("\(pins) in “\(name)”", detail: "\(QueControls.clickPhrase) to choose, \(addHint)",
                          tone: .neutral, duration: 10, primaryAction: choose, alternateAction: addAll)
    }

    /// Shown the moment the click lands, while the board's pins are still being listed (replaces the offer in place).
    static func boardPreparing(name: String) -> PillNotice {
        PillNotice("“\(name)” is joining Que", detail: "Getting pins…", tone: .neutral, duration: nil)
    }

    static func boardAdding(count: Int, name: String) -> PillNotice {
        boardAddingProgress(done: 0, total: count, name: name)
    }

    /// Stays up (no timer) while pins download; updated in place as each one lands.
    static func boardAddingProgress(done: Int, total: Int, name: String) -> PillNotice {
        PillNotice("“\(name)” is joining Que", detail: "\(done) of \(total)", tone: .neutral, duration: nil)
    }

    /// `alreadyInDeck`: pins of this board skipped because they were already in the deck (click and hold to add all).
    static func boardAdded(added: Int, requested: Int, name: String, alreadyInDeck: Int = 0) -> PillNotice {
        let pins = { (n: Int) in n == 1 ? "1 pin" : "\(n) pins" }
        if added < requested {
            return PillNotice("\(added) of \(requested) pins from “\(name)” joined Que",
                              detail: "\(requested - added) couldn't join Que.", tone: .warning, duration: 4)
        }
        if alreadyInDeck > 0 {
            return PillNotice("\(added) new \(added == 1 ? "pin" : "pins") from “\(name)” joined Que",
                              detail: "\(pins(alreadyInDeck)) \(alreadyInDeck == 1 ? "was" : "were") already in Que.",
                              tone: .success, duration: 3)
        }
        // A plain confirmation: brief, like a native macOS toast.
        return PillNotice("\(pins(added)) from “\(name)” joined Que", tone: .success, duration: 2)
    }

    /// The board link was copied again and its pins are all still in the deck. A click still opens the picker.
    static func boardAlreadyAdded(name: String, choose: @escaping () -> Void) -> PillNotice {
        PillNotice("“\(name)” is already in Que", detail: "\(QueControls.clickPhrase) to choose pins anyway",
                   tone: .neutral, duration: 4, alternateAction: choose)
    }

    /// A copied .webm video: macOS can't decode WebM, so it can't become a GIF.
    static func webmUnsupported() -> PillNotice {
        PillNotice("WebM videos can't be turned into GIFs", detail: "Copy an MP4 or MOV version instead.",
                   tone: .warning, duration: 4)
    }

    static func nothingDownloaded() -> PillNotice {
        PillNotice("These pins couldn't join Que", detail: "Try again in a moment.", tone: .error, duration: 5)
    }

    // Things on their way into Que use queue verbs (joining, saving a spot, up next) but never a second noun like
    // "line": Que is the only name for where images go. Titles stay plain; errors stay clear first.

    /// A video link or file was picked up; the dot keeps bouncing (grey) until the GIF lands in Que.
    static func makingGIF() -> PillNotice {
        PillNotice("Making a GIF", detail: "Saving it a spot in Que.", tone: .neutral, duration: 3)
    }

    /// A Pinterest pin link, shown the moment it's copied (we only learn whether it's a video after asking
    /// Pinterest; if it is, `makingGIF` replaces this in place).
    static func gettingPin() -> PillNotice {
        PillNotice("Getting this pin", detail: "It's up next.", tone: .neutral, duration: 3)
    }

    static func gettingGIF() -> PillNotice {
        PillNotice("Getting this GIF", detail: "It's up next.", tone: .neutral, duration: 3)
    }

    static func gifLinkFailed() -> PillNotice {
        PillNotice("This GIF couldn't join Que", detail: "Right-click the GIF and copy its image address again.",
                   tone: .error, duration: 5)
    }

    /// An edited GIF couldn't be made after the preview had closed (the old GIF is still in Que).
    static func gifEditFailed() -> PillNotice {
        PillNotice("This GIF couldn't be updated", detail: "It's unchanged. \(QueControls.clickPhrase) Que to try again.", tone: .error, duration: 5)
    }

    static func gifFailed() -> PillNotice {
        PillNotice("This video couldn't join Que", detail: "Try another link, or an MP4 or MOV version.",
                   tone: .error, duration: 5)
    }

    /// Text copied with ⌘C twice. From the second bit on, the clipboard holds all of them.
    static func textJoined(count: Int) -> PillNotice {
        count == 1
            ? PillNotice("Text joined Que", detail: "⌘C twice on more text to add it.", tone: .success, duration: 3)
            : PillNotice("\(count) bits of text in Que", detail: "⌘V pastes them together.", tone: .success, duration: 3)
    }

    /// At `DeckQueueManager.capacity`: new images are turned away until the user clears Que.
    static func queFull() -> PillNotice {
        PillNotice("Que is full", detail: "Clear Que to add more.", tone: .warning, duration: 4)
    }

    /// Once, after updating, for someone who used to hold ⌥ to call Que over.
    static func optionRetired() -> PillNotice {
        PillNotice("Tap Control twice to call Que", detail: "Holding ⌥ doesn't anymore.", tone: .neutral, duration: 10)
    }

    static func pinFailed() -> PillNotice {
        PillNotice("This pin couldn't join Que", detail: "Copy the link again in a moment.", tone: .error, duration: 5)
    }
}

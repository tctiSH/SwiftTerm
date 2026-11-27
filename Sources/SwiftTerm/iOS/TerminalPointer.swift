//
//  TerminalPointer.swift
//
//  Trackpad and mouse handling for the iOS and visionOS TerminalView: a
//  pointer drag selects text, and a pointer drag of a selection's handle
//  doesn't bring up the edit menu.
//

#if !SWIFTTERM_EMBEDDED
#if os(iOS) || os(visionOS)
import UIKit
import UIKit.UIGestureRecognizerSubclass

/// A pan recognizer that records the type of touch that began its drag, so
/// that a pointer's drag of a selection handle can end without the edit menu.
class TerminalPanGestureRecognizer: UIPanGestureRecognizer {
    /// The type of the touch that began the current drag, or nil before one has.
    var touchType: UITouch.TouchType?

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        touchType = touches.first?.type
        super.touchesBegan(touches, with: event)
    }
}

/// Selects the text a pointer drags over, as a text view does.
///
/// While a program has asked for the mouse, the drag goes to the program,
/// unless Shift is held and the program hasn't asked for Shift as well
/// (XTSHIFTESCAPE). While there is a selection, this drag doesn't start: a
/// drag then moves one of the selection's handles, and a click clears the
/// selection, so that the next drag starts a new one.
@MainActor
final class TerminalPointerSelection: NSObject, UIGestureRecognizerDelegate {
    private weak var terminalView: TerminalView?
    private let drag = UIPanGestureRecognizer()

    /// Where the drag began: the buffer position, which buffer it was in, and
    /// the trim count at the time. The trim count lets the start move up with
    /// its text as more lines are trimmed.
    private var start: (position: Position, buffer: ObjectIdentifier, linesTrimmed: Int)?

    init (terminalView: TerminalView)
    {
        self.terminalView = terminalView
        super.init()
        drag.addTarget(self, action: #selector(dragged(_:)))
        drag.allowedTouchTypes = [NSNumber (value: UITouch.TouchType.indirectPointer.rawValue)]
        drag.allowedScrollTypesMask = []
        drag.delegate = self
        terminalView.addGestureRecognizer(drag)
        // The scroll view's pan takes finger and pencil touches only, so that
        // pointer drags come here. Trackpad and mouse wheel scrolls still
        // reach it, since those are scroll events, not touches.
        terminalView.panGestureRecognizer.allowedTouchTypes = [
            NSNumber (value: UITouch.TouchType.direct.rawValue),
            NSNumber (value: UITouch.TouchType.pencil.rawValue),
        ]
    }

    @objc private func dragged (_ drag: UIPanGestureRecognizer)
    {
        guard let terminalView else { return }
        let point = drag.location(in: terminalView)
        switch drag.state {
        case .began:
            _ = terminalView.becomeFirstResponder()
            terminalView.beginUserSelectionGesture()
            start = terminalView.withTerminal { terminal in
                let buffer = terminal.displayBuffer
                return (terminalView.calculateTapHitLocked(point: point).grid,
                        ObjectIdentifier (buffer), buffer.totalLinesTrimmed)
            }
            select(to: point)
        case .changed:
            select(to: point)
        case .ended, .cancelled:
            // A press that barely moved selects nothing, which Copy would then
            // put on the clipboard in place of whatever was there.
            if (terminalView.getSelection() ?? "").isEmpty {
                terminalView.withTerminal { _ in terminalView.selection.selectNone() }
            } else {
                terminalView.enableSelectionPanGesture()
            }
            terminalView.endUserSelectionGesture()
        default:
            break
        }
    }

    /// Selects from where the drag began to `point`. If the text it began on
    /// is gone, because the other buffer now shows or the scrollback was
    /// cleared, the drag and its selection end instead.
    private func select (to point: CGPoint)
    {
        guard let terminalView, let start else { return }
        let kept = terminalView.withTerminal { terminal -> Bool in
            let buffer = terminal.displayBuffer
            let trimmedSince = buffer.totalLinesTrimmed - start.linesTrimmed
            guard ObjectIdentifier (buffer) == start.buffer, trimmedSince >= 0 else {
                terminalView.selection.selectNone()
                return false
            }
            let row = max (0, start.position.row - trimmedSince)
            let end = terminalView.calculateTapHitLocked(point: point).grid
            terminalView.selection.setSelection(start: Position (col: start.position.col, row: row), end: end)
            return true
        }
        if !kept {
            self.start = nil
            // Turning the recognizer off and on again cancels the drag.
            drag.isEnabled = false
            drag.isEnabled = true
        }
    }

    func gestureRecognizerShouldBegin (_ gestureRecognizer: UIGestureRecognizer) -> Bool
    {
        guard let terminalView else { return false }
        return terminalView.withTerminal { terminal in
            if terminalView.selection.active {
                return false
            }
            guard terminalView.allowMouseReporting, terminal.mouseMode != .off else { return true }
            return terminalView.shiftBypassesMouseReportingLocked(for: gestureRecognizer)
        }
    }

    /// Makes the view's other pointer pans wait until this one has failed to
    /// start. While a program has asked for the mouse, or the alternate
    /// screen is up, one of them takes a drag as soon as it moves, to scroll
    /// the program, and would otherwise take the drags meant to select.
    func gestureRecognizer (_ gestureRecognizer: UIGestureRecognizer,
                            shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool
    {
        let pointer = NSNumber (value: UITouch.TouchType.indirectPointer.rawValue)
        return other !== drag && other.view === terminalView
            && other is UIPanGestureRecognizer && other.allowedTouchTypes.contains(pointer)
    }
}
#endif
#endif // !SWIFTTERM_EMBEDDED

//
//  TerminalEditMenu.swift
//
//  The edit menu of the iOS and visionOS TerminalView, a UIEditMenuInteraction
//  that stays on its text as the view scrolls and the scrollback is trimmed.
//

#if !SWIFTTERM_EMBEDDED
#if os(iOS) || os(visionOS)
import UIKit

/// Shows the terminal view's edit menu, keeps it pointing at its text, and
/// tracks whether it shows.
///
/// The menu offers the standard edit actions that
/// `canPerformAction(_:withSender:)` allows.
@MainActor
final class TerminalEditMenu: NSObject {
    private weak var terminalView: TerminalView?

    private lazy var interaction = UIEditMenuInteraction(delegate: self)

    /// The view the interaction is on, in place of the terminal view. It sits
    /// in the window over the terminal view's visible area, and passes the
    /// menu's actions on to the terminal view.
    ///
    /// UIKit moves a visible menu by itself whenever the menu's view scrolls,
    /// using the last rectangle it was given. Trimming the scrollback scrolls
    /// the terminal view while its text stays still on screen, so a menu on
    /// the terminal view would jump on every trimmed line.
    private let anchor = Anchor()

    private final class Anchor: UIView {
        weak var terminalView: TerminalView?
        override var next: UIResponder? { terminalView }
    }

    /// What the menu points at: a rectangle in the terminal view, and the
    /// trim count it was taken at, `placedRows.linesTrimmed`.
    private var target: (rect: CGRect, linesTrimmed: Int)?

    /// The identifier of the menu showing, or nil for none. Presenting a menu
    /// while another shows can deliver the old one's dismissal after the new
    /// one has appeared; the identifier keeps that late dismissal from marking
    /// the new menu hidden.
    private var shownMenu: Int?
    private var lastMenu = 0

    /// When a menu was last dismissed, in the time base of `UIEvent.timestamp`.
    private var lastDismissal: TimeInterval = -.infinity

    init (terminalView: TerminalView)
    {
        self.terminalView = terminalView
        super.init()
        anchor.terminalView = terminalView
        anchor.accessibilityElementsHidden = true
        anchor.addInteraction(interaction)
        windowChanged()
    }

    /// Moves the anchor to the terminal view's window, and hides the menu
    /// when the view leaves it. Called from `didMoveToWindow`.
    func windowChanged ()
    {
        guard let window = terminalView?.window else {
            dismiss()
            anchor.removeFromSuperview()
            return
        }
        if anchor.superview !== window {
            // At the back, so it covers nothing the window shows.
            window.insertSubview(anchor, at: 0)
        }
        placeAnchor()
    }

    /// Puts the anchor over the visible part of the terminal view. Its place
    /// in the window doesn't change as the view scrolls.
    private func placeAnchor ()
    {
        guard let terminalView, let window = anchor.superview else { return }
        anchor.frame = terminalView.convert(terminalView.bounds, to: window)
    }

    /// Shows the menu, pointing at `region`, a rectangle in the terminal view.
    func present (region: CGRect)
    {
        guard let terminalView, anchor.window != nil else { return }
        placeAnchor()
        // The menu takes its appearance and tint from the anchor, which sits
        // outside the terminal view's hierarchy.
        anchor.overrideUserInterfaceStyle = terminalView.traitCollection.userInterfaceStyle
        anchor.tintColor = terminalView.tintColor
        target = (region, terminalView.placedRows.linesTrimmed)
        lastMenu += 1
        // UIKit asks the responder under the source point for the menu's
        // actions, so the point must be inside the anchor, whose next responder
        // is the terminal view. A selection can reach past the visible rows, so
        // the point is clamped.
        let point = terminalView.convert(CGPoint(x: region.midX, y: region.minY), to: anchor)
        let bounds = anchor.bounds
        let sourcePoint = CGPoint(x: min(max(point.x, bounds.minX), bounds.maxX),
                                  y: min(max(point.y, bounds.minY), bounds.maxY))
        interaction.presentEditMenu(
            with: UIEditMenuConfiguration(identifier: NSNumber(value: lastMenu),
                                          sourcePoint: sourcePoint))
    }

    /// Whether the menu was showing at `time`, in the time base of
    /// `UIEvent.timestamp`. A tap outside the menu dismisses it as soon as the
    /// touch begins, so the menu is gone by the time the tap is recognized;
    /// this still answers for when the touch began.
    func wasVisible (at time: TimeInterval) -> Bool
    {
        shownMenu != nil || lastDismissal >= time
    }

    /// Hides the menu, if it shows.
    func dismiss ()
    {
        interaction.dismissMenu()
        // UIKit calls `willDismissMenuFor` only for a menu that still shows.
        shownMenu = nil
    }

    /// Moves the menu, if it shows, to stay on its text, or hides it once that
    /// text has been trimmed from the scrollback. UIKit would put a menu with
    /// no target rectangle at its source point, over other text, so it is
    /// hidden instead.
    func updatePosition ()
    {
        guard shownMenu != nil else { return }
        let rect = targetRect()
        guard !rect.isNull, rect.maxY > 0 else {
            dismiss()
            return
        }
        placeAnchor()
        interaction.updateVisibleMenuPosition(animated: false)
    }

    /// The rectangle in the terminal view that the menu points at, moved up a
    /// row for each line trimmed since it was taken; `.null` for none. Also
    /// `.null` after the scrollback was cleared, which starts the trim count
    /// again from 0, so the two counts can't be compared.
    private func targetRect () -> CGRect
    {
        guard let terminalView, let target,
              target.linesTrimmed <= terminalView.placedRows.linesTrimmed else {
            return .null
        }
        let trimmedSince = terminalView.placedRows.linesTrimmed - target.linesTrimmed
        return target.rect.offsetBy(
            dx: 0, dy: -CGFloat(trimmedSince) * terminalView.cellDimension.height)
    }
}

extension TerminalEditMenu: @preconcurrency UIEditMenuInteractionDelegate {
    /// Asked as the menu shows, and again for each `updateVisibleMenuPosition`.
    func editMenuInteraction (_ interaction: UIEditMenuInteraction,
                              targetRectFor configuration: UIEditMenuConfiguration) -> CGRect
    {
        let rect = targetRect()
        guard let terminalView, !rect.isNull else { return .null }
        return terminalView.convert(rect, to: anchor)
    }

    func editMenuInteraction (_ interaction: UIEditMenuInteraction,
                              willPresentMenuFor configuration: UIEditMenuConfiguration,
                              animator: any UIEditMenuInteractionAnimating)
    {
        shownMenu = (configuration.identifier as? NSNumber)?.intValue
    }

    func editMenuInteraction (_ interaction: UIEditMenuInteraction,
                              willDismissMenuFor configuration: UIEditMenuConfiguration,
                              animator: any UIEditMenuInteractionAnimating)
    {
        lastDismissal = CACurrentMediaTime()
        if shownMenu == (configuration.identifier as? NSNumber)?.intValue {
            shownMenu = nil
        }
    }
}
#endif
#endif // !SWIFTTERM_EMBEDDED

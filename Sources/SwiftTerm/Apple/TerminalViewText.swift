//
//  TerminalViewText.swift
//
//  What a host can read of a TerminalView's text and layout.
//
#if !SWIFTTERM_EMBEDDED
#if os(iOS) || os(visionOS) || os(macOS)
import Foundation

extension TerminalView {
    /// The size of a cell, in points.
    public var cellSize: CGSize {
#if os(macOS)
        cellDimension ?? .zero
#else
        cellDimension
#endif
    }

    /// The text of a buffer, one string per line, oldest kept line first. A
    /// line that wrapped onto several rows comes back whole, without the
    /// spaces at its end. It is all read under one hold of the terminal's
    /// lock, so parsing output waits until it is done.
    public func lines (kind: Terminal.BufferKind = .active) -> [String]
    {
        withTerminal { terminal in
            let buffer = terminal.bufferFromKind(kind: kind)
            var lines: [String] = []
            for row in 0..<buffer.lines.count {
                // A row that continues on the next keeps its trailing spaces,
                // which are part of the line's text.
                let wraps = row + 1 < buffer.lines.count && buffer.lines[row + 1].isWrapped
                let text = terminalReplacingNulls(buffer.translateBufferLineToString(
                    lineIndex: row, trimRight: !wraps, skipNullCellsFollowingWide: true,
                    textProvider: { terminal.getText(for: $0) }))
                if buffer.lines[row].isWrapped, !lines.isEmpty {
                    lines[lines.count - 1] += text
                } else {
                    lines.append(text)
                }
            }
            return lines
        }
    }
}
#endif
#endif // !SWIFTTERM_EMBEDDED

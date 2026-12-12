import AppKit
import SwiftUI

/// The parts of a Workbench line, for `ScratchpadRowLayout`.
enum ScratchpadRowSlot {
    /// The line number on the left.
    case gutter
    /// The text field.
    case input
    /// The answer: the result, its decimal or exact form, the note and chips.
    case answer
    /// The line's ⋯ menu on the right.
    case accessory
}

private struct ScratchpadRowSlotKey: LayoutValueKey {
    static let defaultValue: ScratchpadRowSlot = .input
}

extension View {
    /// Tells `ScratchpadRowLayout` which part of the line this view is.
    func scratchpadRowSlot(_ slot: ScratchpadRowSlot) -> some View {
        layoutValue(key: ScratchpadRowSlotKey.self, value: slot)
    }
}

/// Lays out a Workbench line: line number, input, answer, menu.
///
/// The answer sits on the input's line, right-aligned, while both fit. When they don't, the
/// answer moves to its own line below the input, still right-aligned, so it's never cut off and
/// the input never has to scroll under it. The line number and the menu stay centred on the
/// input's line either way.
struct ScratchpadRowLayout: Layout {
    /// The width the typed text needs (see `inputTextWidth(_:font:)`).
    var inputTextWidth: CGFloat
    var gutterWidth: CGFloat = 24
    var columnSpacing: CGFloat = 14
    var accessorySpacing: CGFloat = 8
    /// Space between the input and an answer beside it.
    var answerSpacing: CGFloat = 20
    /// Space between the input and an answer below it.
    var lineGap: CGFloat = 2

    /// The width `text` needs in `font`, with room for the caret.
    static func inputTextWidth(_ text: String, font: NSFont) -> CGFloat {
        guard !text.isEmpty else { return 0 }
        let width = (text as NSString).size(withAttributes: [.font: font]).width
        return ceil(width) + 8
    }

    private struct Frames {
        var size: CGSize = .zero
        var gutter: CGRect = .zero
        var input: CGRect = .zero
        var answer: CGRect = .zero
        var accessory: CGRect = .zero
    }

    private func frames(width proposedWidth: CGFloat?, subviews: Subviews) -> Frames {
        func subview(in slot: ScratchpadRowSlot) -> LayoutSubview? {
            subviews.first(where: { $0[ScratchpadRowSlotKey.self] == slot })
        }
        let gutter = subview(in: .gutter)
        let input = subview(in: .input)
        let answer = subview(in: .answer)
        let accessory = subview(in: .accessory)

        let gutterSize = gutter?.sizeThatFits(.unspecified) ?? .zero
        let accessorySize = accessory?.sizeThatFits(.unspecified) ?? .zero
        let answerIdeal = answer?.sizeThatFits(.unspecified) ?? .zero
        let hasAnswer = answerIdeal.width > 0.5 && answerIdeal.height > 0.5

        let leading = gutter == nil ? 0 : gutterWidth + columnSpacing
        let trailing = accessory == nil ? 0 : accessorySize.width + accessorySpacing

        let naturalContent = inputTextWidth + (hasAnswer ? answerSpacing + answerIdeal.width : 0)
        let totalWidth = proposedWidth ?? (leading + max(naturalContent, 60) + trailing)
        let contentWidth = max(totalWidth - leading - trailing, 0)

        let fitsInline = hasAnswer && inputTextWidth + answerSpacing + answerIdeal.width <= contentWidth

        var result = Frames()
        let inputWidth = fitsInline ? contentWidth - answerSpacing - answerIdeal.width : contentWidth
        let inputHeight = input?.sizeThatFits(ProposedViewSize(width: inputWidth, height: nil)).height ?? 0

        // The input's line: as tall as the tallest thing on it.
        var lineHeight = max(inputHeight, accessorySize.height, gutterSize.height)
        if fitsInline {
            lineHeight = max(lineHeight, answerIdeal.height)
        }
        let lineMid = lineHeight / 2

        result.input = CGRect(x: leading, y: lineMid - inputHeight / 2, width: inputWidth, height: inputHeight)
        result.gutter = CGRect(
            x: 0,
            y: lineMid - gutterSize.height / 2,
            width: gutterWidth,
            height: gutterSize.height
        )
        result.accessory = CGRect(
            x: totalWidth - accessorySize.width,
            y: lineMid - accessorySize.height / 2,
            width: accessorySize.width,
            height: accessorySize.height
        )

        var totalHeight = lineHeight
        if hasAnswer {
            if fitsInline {
                result.answer = CGRect(
                    x: leading + contentWidth - answerIdeal.width,
                    y: lineMid - answerIdeal.height / 2,
                    width: answerIdeal.width,
                    height: answerIdeal.height
                )
            } else {
                // Its own line, right-aligned; an answer wider than the line scrolls (see the view).
                let answerWidth = min(answerIdeal.width, contentWidth)
                result.answer = CGRect(
                    x: leading + contentWidth - answerWidth,
                    y: lineHeight + lineGap,
                    width: answerWidth,
                    height: answerIdeal.height
                )
                totalHeight = lineHeight + lineGap + answerIdeal.height
            }
        }

        result.size = CGSize(width: totalWidth, height: totalHeight)
        return result
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        frames(width: proposal.width, subviews: subviews).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let f = frames(width: bounds.width, subviews: subviews)
        for subview in subviews {
            let frame: CGRect
            switch subview[ScratchpadRowSlotKey.self] {
            case .gutter: frame = f.gutter
            case .input: frame = f.input
            case .answer: frame = f.answer
            case .accessory: frame = f.accessory
            }
            subview.place(
                at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                anchor: .topLeading,
                proposal: ProposedViewSize(width: frame.width, height: frame.height)
            )
        }
    }
}

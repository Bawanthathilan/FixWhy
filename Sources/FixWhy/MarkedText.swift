import FixWhyCore
import SwiftUI

/// The rewritten text with each old word crossed out above its fix. Click a fix to choose it.
struct MarkedText: View {
    var pieces: [MarkedPiece]
    @Binding var selected: Int

    private struct Atom {
        var text: String
        var fix: Int?
        var old: String?
    }

    /// Atoms with no space between them. A line can only break between units.
    private struct Unit: Identifiable {
        var id: Int
        var atoms: [Atom]
        var breaks = 0
    }

    var body: some View {
        FlowLayout(space: 5, lineSpacing: 4) {
            ForEach(units) { unit in
                HStack(alignment: .bottom, spacing: 0) {
                    ForEach(Array(unit.atoms.enumerated()), id: \.offset) { _, atom in view(atom) }
                }
                .layoutValue(key: LineBreaks.self, value: unit.breaks)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(pieces.map(\.text).joined())
    }

    @ViewBuilder private func view(_ atom: Atom) -> some View {
        if let fix = atom.fix {
            let isOn = fix == selected
            Button { selected = fix } label: {
                VStack(alignment: .leading, spacing: 0) {
                    Text(atom.old ?? " ")
                        .font(.system(size: 13, weight: .medium))
                        .strikethrough(atom.old != nil && atom.old != "+")
                        .foregroundStyle(Theme.old)
                        .lineLimit(1)
                        .frame(height: 17)
                        .padding(.leading, 4)
                    Text(atom.text)
                        .font(.system(size: 18, weight: .medium))
                        .foregroundStyle(isOn ? Theme.onAction : Theme.ink)
                        .lineLimit(1)
                        .padding(.horizontal, 4)
                        .frame(height: 26)
                        .background(isOn ? Theme.action : Theme.mark, in: .rect(cornerRadius: 4))
                }
                .frame(maxWidth: 200, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(atom.old == "+" ? "Added \(atom.text)" : "\(atom.old ?? "") changed to \(atom.text)")
            .accessibilityAddTraits(isOn ? .isSelected : [])
        } else {
            Text(atom.text)
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(Theme.ink)
                .frame(height: 26)
                .accessibilityHidden(true)
        }
    }

    private var units: [Unit] {
        var units = [Unit(id: 0, atoms: [])]
        var fix = -1
        func next() { if !units[units.count - 1].atoms.isEmpty { units.append(Unit(id: units.count, atoms: [])) } }

        for piece in pieces {
            if let change = piece.fix {
                fix += 1
                let old = change.old.isEmpty ? "+" : change.old.replacingOccurrences(of: "\n", with: " ")
                // A short fix stays together. A long one wraps like normal words.
                let words = piece.text.count <= 22 && !piece.text.contains("\n")
                    ? [piece.text] : piece.text.split(whereSeparator: \.isWhitespace).map(String.init)
                for (index, word) in words.enumerated() {
                    if index > 0 { next() }
                    units[units.count - 1].atoms.append(Atom(text: word, fix: fix, old: index == 0 ? old : nil))
                }
                continue
            }
            var word = ""
            func flush() {
                if !word.isEmpty { units[units.count - 1].atoms.append(Atom(text: word)) }
                word = ""
            }
            for character in piece.text {
                if character.isWhitespace {
                    flush()
                    next()
                    if character.isNewline { units[units.count - 1].breaks += 1 }
                } else {
                    word.append(character)
                }
            }
            flush()
        }
        return units.filter { !$0.atoms.isEmpty }
    }
}

private struct LineBreaks: LayoutValueKey { static let defaultValue = 0 }

/// Places views like words in a paragraph.
private struct FlowLayout: Layout {
    var space: CGFloat
    var lineSpacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 400
        return CGSize(width: width, height: arrange(width, subviews).height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (view, frame) in zip(subviews, arrange(bounds.width, subviews).frames) {
            view.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY), proposal: .init(frame.size))
        }
    }

    private func arrange(_ width: CGFloat, _ subviews: Subviews) -> (frames: [CGRect], height: CGFloat) {
        let rowHeight: CGFloat = 43 // old word above, new word below
        var x: CGFloat = 0, y: CGFloat = 0
        var frames: [CGRect] = []
        for view in subviews {
            var size = view.sizeThatFits(.unspecified)
            size.width = min(size.width, width)
            let breaks = view[LineBreaks.self]
            if !frames.isEmpty, breaks > 0 || x + size.width > width {
                x = 0
                y += (rowHeight + lineSpacing) * CGFloat(max(breaks, 1))
            }
            frames.append(CGRect(x: x, y: y + rowHeight - size.height, width: size.width, height: size.height))
            x += size.width + space
        }
        return (frames, frames.isEmpty ? 0 : y + rowHeight)
    }
}

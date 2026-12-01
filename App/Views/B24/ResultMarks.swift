import SwiftUI

// MARK: - Build 25 (owner IMG_9066/9067): a finished game's result in colour — W green, L muted red, D amber.

/// A small filled result chip ("W" / "L" / "D" in the app language) beside a crest or in a form strip.
struct ResultChip: View {
    let tone: ResultTone
    var size: CGFloat = 11.5
    var body: some View {
        if let c = tone.color, let l = tone.letter {
            Text(l)
                .font(.system(size: size, weight: .heavy, design: .rounded))
                .foregroundStyle(DS.night)
                .lineLimit(1).fixedSize()
                .frame(minWidth: size * 1.55, minHeight: size * 1.55)
                .padding(.horizontal, 2)
                .background(RoundedRectangle(cornerRadius: size * 0.42, style: .continuous).fill(c))
                .accessibilityLabel(tone.spoken ?? l)
        }
    }
}

extension View {
    /// Result colour on a name or score; before the end (plain) it keeps `base` and the old loser dimming.
    func resultTint(_ t: ResultTone, base: Color = DS.pearl) -> some View {
        foregroundStyle(t.color ?? base).opacity(t.color == nil ? t.opacity : 1)
    }
}

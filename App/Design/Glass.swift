import SwiftUI
import UIKit

// MARK: - Build 10: Liquid Glass
//
// iOS 26 draws the system Liquid Glass (`glassEffect`); older systems get a tinted material with a light edge,
// so every button, chip, segmented control, card and the menu keep the same shape and weight everywhere.

@available(iOS 26.0, *)
private func i20GlassStyle(_ tint: Color?, _ interactive: Bool) -> Glass {
    var g = Glass.regular
    if let tint { g = g.tint(tint) }
    if interactive { g = g.interactive() }
    return g
}

extension View {
    /// Liquid Glass in `shape` (iOS 26), tinted ultra-thin material before.
    @ViewBuilder
    func i20Glass<S: Shape>(_ shape: S, tint: Color? = nil, interactive: Bool = false) -> some View {
        if #available(iOS 26.0, *) {
            self.glassEffect(i20GlassStyle(tint, interactive), in: shape)
        } else {
            self
                .background(shape.fill((tint ?? Color.white).opacity(tint == nil ? 0.05 : 0.22)))
                .background(shape.fill(.ultraThinMaterial))
                .overlay(shape.stroke(Color.white.opacity(0.12), lineWidth: 1))
        }
    }

    /// The big glass card (Home, league pages, game card sections): 28 pt continuous corners.
    func glassCard(tint: Color? = nil, radius: CGFloat = 28) -> some View {
        i20Glass(RoundedRectangle(cornerRadius: radius, style: .continuous), tint: tint)
    }
}

/// Round glass button (header search, share, close of a drawer …).
struct GlassCircleButton: View {
    let glyph: String
    var size: CGFloat = 44
    var tint: Color? = nil
    let action: () -> Void
    var body: some View {
        Button(action: { Haptics.select(); action() }) {
            Glyph(name: glyph, size: size * 0.46)
                .foregroundStyle(DS.pearl)
                .frame(width: size, height: size)
                .contentShape(Circle())
                .i20Glass(Circle(), tint: tint, interactive: true)
        }
        .buttonStyle(.plain)
    }
}

/// Glass segmented control ("Yesterday · Today · Upcoming"): the selected segment is a brighter glass lozenge
/// that slides between segments.
struct GlassSegmented<T: Hashable>: View {
    let items: [T]
    @Binding var selection: T
    var tint: Color = DS.emerald
    let title: (T) -> String
    @Namespace private var ns
    var body: some View {
        HStack(spacing: 0) {
            ForEach(items, id: \.self) { item in
                let on = item == selection
                Button {
                    guard !on else { return }
                    Haptics.select()
                    // Build 11: content switches at once; only the lozenge slides (animation on this control only).
                    selection = item
                } label: {
                    Text(title(item))
                        .font(.system(size: 15.5, weight: on ? .semibold : .medium))
                        .foregroundStyle(on ? DS.pearl : DS.pearl.opacity(0.62))
                        .lineLimit(1).minimumScaleFactor(0.8)
                        .transaction { $0.animation = nil }
                        .frame(maxWidth: .infinity).frame(height: 38)
                        .background {
                            if on {
                                Capsule().fill(tint.opacity(0.34))
                                    .overlay(Capsule().stroke(Color.white.opacity(0.16), lineWidth: 1))
                                    .matchedGeometryEffect(id: "seg", in: ns)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .animation(DS.Motion.move, value: selection)
        .padding(3)
        .background(Capsule().fill(Color.black.opacity(0.22)))
        .overlay(Capsule().stroke(Color.white.opacity(0.08), lineWidth: 1))
    }
}

/// Glass chip (filters): brighter glass when selected.
struct GlassChip: View {
    let title: String
    var glyph: String? = nil
    var selected: Bool
    var tint: Color = DS.emerald
    let action: () -> Void
    var body: some View {
        Button(action: { Haptics.select(); withAnimation(DS.Motion.tap) { action() } }) {
            HStack(spacing: 6) {
                if let glyph { Glyph(name: glyph, size: 15) }
                Text(title).font(.system(size: 14.5, weight: .semibold)).lineLimit(1)
            }
            .foregroundStyle(selected ? DS.pearl : DS.mist)
            .padding(.horizontal, 14).frame(height: 36)
            .background(Capsule().fill(selected ? tint.opacity(0.30) : Color.clear))
            .i20Glass(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// Page background that steps aside on a main screen (the shell's section backdrop shows instead).
struct MainAwareBase: View {
    var color: Color = Theme.base
    @Environment(\.i20Main) private var isMain
    var body: some View {
        if isMain { Color.clear } else { color.ignoresSafeArea() }
    }
}

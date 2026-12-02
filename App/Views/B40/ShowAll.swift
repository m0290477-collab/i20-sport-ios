import SwiftUI

// MARK: - b40 (audit): one "Show all" control for every long list

/// The one "Show all (N more)" / "Show less" row under a long list (squads, rosters, results, fixtures, transfers,
/// previous meetings). Same look everywhere; 44 pt tall so it is easy to hit.
struct ShowAllButton: View {
    /// Rows the list is holding back.
    let more: Int
    /// The list is open (the row then reads "Show less"; pass false for a one-way "Show all").
    var expanded: Bool = false
    var tint: Color = DS.mint
    let action: () -> Void

    var body: some View {
        Button { Haptics.select(); action() } label: {
            Text(expanded ? L.s("Show less") : L.f("Show all (%d more)", more))
                .font(.rounded(14, .bold)).foregroundStyle(tint)
                .frame(maxWidth: .infinity).frame(minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

enum ShowAll {
    /// The first `first` rows of a grouped list (group headers kept), or every row when `all`.
    static func groups<G, T>(_ groups: [(G, [T])], first: Int, all: Bool) -> [(G, [T])] {
        guard !all else { return groups }
        var left = first
        var out: [(G, [T])] = []
        for g in groups where left > 0 {
            let rows = Array(g.1.prefix(left))
            left -= rows.count
            if !rows.isEmpty { out.append((g.0, rows)) }
        }
        return out
    }
}

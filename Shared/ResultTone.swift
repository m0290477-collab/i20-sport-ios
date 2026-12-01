import SwiftUI

/// Build 13 (owner, IMG_8924): in a finished game the winner and the loser must look different everywhere a
/// result shows. Winner: bright + bold. Loser: dimmed to ~45 %. Draw (or unknown): both normal.
public enum ResultTone: Equatable, Sendable {
    case plain, win, loss, draw
    /// Opacity for the side's name and score.
    public var opacity: Double { self == .loss ? 0.45 : 1 }
    public var isWin: Bool { self == .win }
    public var isLoss: Bool { self == .loss }
    /// Weight for a name: winner bold, loser regular, others keep `base`.
    public func weight(_ base: Font.Weight) -> Font.Weight {
        switch self { case .win: return base == .heavy || base == .black ? base : .bold
                      case .loss: return .regular
                      default: return base }
    }
    /// Weight for a score numeral: winner heavy, loser semibold, others keep `base`.
    public func scoreWeight(_ base: Font.Weight) -> Font.Weight {
        switch self { case .win: return .heavy; case .loss: return .semibold; default: return base }
    }

    /// Tones for two plain score numbers (H2H rows, last meetings, past results), higher score wins.
    public static func pair(_ a: Int?, _ b: Int?) -> (ResultTone, ResultTone) {
        guard let a, let b else { return (.plain, .plain) }
        if a == b { return (.draw, .draw) }
        return a > b ? (.win, .loss) : (.loss, .win)
    }
    /// Same from a text score like "2 - 1" / "2–1" (first number = first side). Penalties "(4-3)" decide a level score.
    public static func pair(text: String) -> (ResultTone, ResultTone) {
        let nums = text.split(whereSeparator: { !$0.isNumber }).compactMap { Int($0) }
        guard nums.count >= 2 else { return (.plain, .plain) }
        if nums[0] == nums[1], nums.count >= 4 { return pair(nums[2], nums[3]) }
        return pair(nums[0], nums[1])
    }
}

extension GameText {
    /// The side's result tone. Uses the feed's winner flag first (penalties / aggregate winners), then the score.
    public static func tone(_ c: Competitor?, in g: Game) -> ResultTone {
        guard let c, g.state == .post else { return .plain }
        if g.competitors.contains(where: { $0.isWinner == true }) {
            // Races / golf fields: only the winner stands out; nobody else is "the loser".
            return c.isWinner == true ? .win : (g.competitors.count == 2 ? .loss : .plain)
        }
        guard g.competitors.count == 2, g.sport.isTeamSport || g.sport == .mma || g.sport == .tennis else {
            return .plain
        }
        let mine = Double(c.score ?? ""), other = g.competitors.first(where: { $0.id != c.id }).flatMap { Double($0.score ?? "") }
        guard let mine, let other else { return .plain }
        if mine == other { return .draw }
        if g.sport == .tennis || g.sport == .mma { return .plain } // no reliable set totals without the flag
        return mine > other ? .win : .loss
    }
}

extension View {
    /// Dims the loser (0.45); winner and draw stay at full brightness.
    public func resultTone(_ t: ResultTone) -> some View { opacity(t.opacity) }
}

extension GameText {
    /// One `Text` with both scores, the loser's number at 45 % (widgets, Lock Screen, Live Activity).
    public static func toneScore(_ g: Game, hidden: Bool, sep: String = "–", base: Color = .white,
                                 sepColor: Color? = nil) -> Text {
        let l = g.leftSide?.score ?? "0", r = g.rightSide?.score ?? "0"
        let lt = hidden ? ResultTone.plain : tone(g.leftSide, in: g), rt = hidden ? ResultTone.plain : tone(g.rightSide, in: g)
        return Text(l).foregroundColor(base.opacity(lt.opacity))
            + Text(sep).foregroundColor(sepColor ?? base.opacity(0.55))
            + Text(r).foregroundColor(base.opacity(rt.opacity))
    }
}

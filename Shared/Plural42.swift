import Foundation

/// Build 42 (owner IMG_9205: "1 assists"): counted nouns with the singular for one, in every language.
public enum Plural {
    public static func goals(_ n: Int) -> String { n == 1 ? L.s("1 goal") : L.f("%d goals", n) }
    public static func assists(_ n: Int) -> String { n == 1 ? L.s("1 assist") : L.f("%d assists", n) }
    public static func apps(_ n: Int) -> String { n == 1 ? L.s("1 app") : L.f("%d apps", n) }
}

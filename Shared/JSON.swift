import Foundation

/// Lenient read-only view over JSONSerialization output.
/// ESPN changes field types between endpoints (score is "2" on the scoreboard and
/// {"value":2,"displayValue":"2"} on team schedules; jersey is sometimes a number), so a
/// dynamic accessor is sturdier than strict Codable structs and avoids decoding the
/// 90% of each payload we never use.
public struct J: @unchecked Sendable {
    public let raw: Any?
    public init(_ raw: Any?) { self.raw = raw }
    public init(data: Data) throws { raw = try PerfHooks.span("json.decode") { () throws -> Any? in try JSONSerialization.jsonObject(with: data) } }

    public subscript(_ key: String) -> J { J((raw as? [String: Any])?[key]) }
    public subscript(_ i: Int) -> J {
        guard let a = raw as? [Any], i >= 0, i < a.count else { return J(nil) }
        return J(a[i])
    }

    public var exists: Bool { raw != nil && !(raw is NSNull) }
    public var array: [J] { (raw as? [Any])?.map(J.init) ?? [] }
    /// cricket-gaps: object payloads keyed by id (the ball-by-ball commentaries) need dictionary access.
    public var dictionary: [String: J] { (raw as? [String: Any])?.mapValues(J.init) ?? [:] }
    public var dict: [String: J] { ((raw as? [String: Any]) ?? [:]).mapValues(J.init) }

    public var string: String? {
        switch raw {
        case let s as String: return s
        case let n as NSNumber:
            let d = n.doubleValue
            return d == d.rounded() && abs(d) < 1e15 ? String(Int(d)) : String(d)
        default: return nil
        }
    }
    public var int: Int? {
        if let n = raw as? NSNumber { return n.intValue }
        if let s = raw as? String { return Int(s) ?? Double(s).map { Int($0) } }
        return nil
    }
    public var double: Double? {
        if let n = raw as? NSNumber { return n.doubleValue }
        if let s = raw as? String { return Double(s.replacingOccurrences(of: ",", with: "").replacingOccurrences(of: "%", with: "")) }
        return nil
    }
    public var bool: Bool? {
        if let n = raw as? NSNumber { return n.boolValue }
        if let s = raw as? String { return s == "true" || s == "1" }
        return nil
    }
    public var url: URL? { string.flatMap(URL.init(string:)) }

    /// Value that may be a plain string or an object with displayValue (scores, records).
    public var displayValue: String? {
        if let s = self["displayValue"].string { return s }
        if let s = self["summary"].string { return s }
        if raw is [String: Any] { return self["value"].string }
        return string
    }
}

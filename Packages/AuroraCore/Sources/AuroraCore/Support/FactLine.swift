import Foundation

/// Short facts one after another with a dot between them, as in
/// "22 min average wait · 31 min drive · No rain expected".
public enum FactLine {
    /// The longest fact that is kept whole. A longer one, such as a parade's full name,
    /// can be wider than a phone's line, and has to be free to wrap.
    static let longestWhole = 28

    /// The facts as text that wraps well. Each dot keeps to the fact before it, so no line
    /// starts with a dot, and a short fact keeps together, so a line never ends in the
    /// middle of "No rain expected".
    ///
    /// - Parameter isStacked: Puts each fact on a line of its own instead, without dots. For
    ///   the largest text on a phone, where a fact fills the line and its dot would be left
    ///   alone on the next.
    public static func text(_ facts: [String], isStacked: Bool = false) -> String {
        guard !isStacked else { return facts.joined(separator: "\n") }
        return facts
            .map { $0.count > longestWhole ? $0 : $0.replacingOccurrences(of: " ", with: noBreak) }
            .joined(separator: "\(noBreak)\(noBreak)·  ")
    }

    /// A space that lines don't break at.
    private static let noBreak = "\u{00A0}"
}

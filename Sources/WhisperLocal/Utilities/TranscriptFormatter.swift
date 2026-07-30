import Foundation

enum TranscriptFormatter {
    static func normalized(_ parts: [String]) -> String {
        parts
            .joined(separator: " ")
            .split(whereSeparator: { $0.isWhitespace })
            .joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

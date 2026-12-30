import Foundation

struct Cue: Hashable {
    let start: Double
    let end: Double
    let text: String
}

/// Reads .srt and .vtt files.
enum SubtitleParser {
    static func parse(_ data: Data) -> [Cue] {
        let s: String?
        if data.starts(with: [0xFF, 0xFE]) || data.starts(with: [0xFE, 0xFF]) {
            s = String(data: data, encoding: .utf16)
        } else {
            s = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .windowsCP1252) ?? String(data: data, encoding: .isoLatin1)
        }
        return parse(s ?? "")
    }

    static func parse(_ raw: String) -> [Cue] {
        let text = raw.replacingOccurrences(of: "\u{FEFF}", with: "").replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        var cues: [Cue] = []
        var start = 0.0, end = 0.0, inside = false
        var lines: [String] = []
        func close() {
            defer { lines = []; inside = false }
            guard inside, end > start else { return }
            let t = clean(lines.joined(separator: "\n"))
            if !t.isEmpty { cues.append(Cue(start: start, end: end, text: t)) }
        }
        for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
            if let r = line.range(of: "-->") {
                if inside, let last = lines.last, Int(last.trimmingCharacters(in: .whitespaces)) != nil { lines.removeLast() }
                close()
                let right = line[r.upperBound...].trimmingCharacters(in: .whitespaces).split(separator: " ").first.map(String.init) ?? ""
                if let a = seconds(String(line[..<r.lowerBound])), let b = seconds(right) { start = a; end = b; inside = true }
            } else if line.trimmingCharacters(in: .whitespaces).isEmpty {
                close()
            } else if inside {
                lines.append(String(line))
            }
        }
        close()
        return cues.sorted { $0.start < $1.start }
    }

    static func seconds(_ s: String) -> Double? {
        let parts = s.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".").split(separator: ":").map { Double($0.trimmingCharacters(in: .whitespaces)) }
        guard (2...3).contains(parts.count), !parts.contains(where: { $0 == nil }) else { return nil }
        return parts.compactMap { $0 }.reduce(0) { $0 * 60 + $1 }
    }

    private static func clean(_ s: String) -> String {
        var t = s.replacingOccurrences(of: #"<[^>]+>|\{\\[^}]*\}"#, with: "", options: .regularExpression)
        for (a, b) in ["&amp;": "&", "&lt;": "<", "&gt;": ">", "&nbsp;": " ", "&quot;": "\"", "&#39;": "'", "\\N": "\n"] { t = t.replacingOccurrences(of: a, with: b) }
        return t.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.joined(separator: "\n")
    }
}

extension Array where Element == Cue {
    /// The lines on screen at a moment, found by halving the list instead of walking it.
    func text(at t: Double) -> String? {
        var lo = 0, hi = count
        while lo < hi { let mid = (lo + hi) / 2; if self[mid].start <= t { lo = mid + 1 } else { hi = mid } }
        let on = self[Swift.max(0, lo - 3)..<lo].filter { t < $0.end }
        return on.isEmpty ? nil : on.map(\.text).joined(separator: "\n")
    }
}

import Foundation

/// Reads JSON that may still be arriving: closes an unfinished string, drops a dangling key or
/// comma, and closes open objects and arrays, so the text so far can be shown while it streams.
public enum PartialJSON {
    public static func parse(_ text: String) -> Any? {
        guard let start = text.firstIndex(where: { $0 == "{" || $0 == "[" }) else { return nil }
        let s = String(text[start...])
        if let v = decode(s) { return v }
        return decode(repair(s))
    }

    static func decode(_ s: String) -> Any? {
        try? JSONSerialization.jsonObject(with: Data(s.utf8), options: [.fragmentsAllowed])
    }

    static func repair(_ s: String) -> String {
        var stack: [Character] = []
        var inString = false, escaped = false
        var out = ""
        for c in s {
            out.append(c)
            if inString {
                if escaped { escaped = false }
                else if c == "\\" { escaped = true }
                else if c == "\"" { inString = false }
                continue
            }
            switch c {
            case "\"": inString = true
            case "{", "[": stack.append(c)
            case "}", "]": if !stack.isEmpty { stack.removeLast() }
            default: break
            }
            if stack.isEmpty { break }   // the value is complete: ignore anything after it
        }
        if inString {
            if escaped { out.removeLast() }
            out.append("\"")
        }
        // Drop what can't be closed: a trailing comma, a key without a value, a half-written literal.
        func trim() {
            while let l = out.last, l.isWhitespace { out.removeLast() }
        }
        trim()
        for _ in 0..<3 {
            if out.hasSuffix(",") { out.removeLast(); trim() }
            if out.hasSuffix(":") {
                out.removeLast(); trim()
                if out.hasSuffix("\""), let q = out.dropLast().lastIndex(of: "\"") { out = String(out[..<q]); trim() }
                if out.hasSuffix(",") { out.removeLast(); trim() }
            }
            // A key with no colon yet inside an object: {"a":1,"ke"
            if stack.last == "{", out.hasSuffix("\""), let q = out.dropLast().lastIndex(of: "\"") {
                let before = out[..<q].trimmingCharacters(in: .whitespaces)
                if before.hasSuffix(",") || before.hasSuffix("{") {
                    out = String(out[..<q]); trim()
                    if out.hasSuffix(",") { out.removeLast(); trim() }
                }
            }
            // Half-written true/false/null/number at the end.
            if let r = out.range(of: #"[,:\[]\s*(t|tr|tru|f|fa|fal|fals|n|nu|nul|-)$"#, options: .regularExpression) {
                out = String(out[..<out.index(after: r.lowerBound)]); trim()
            }
        }
        for open in stack.reversed() { out.append(open == "{" ? "}" : "]") }
        return out
    }
}

/// JSON with keys kept in the order written: structured-output servers make the model write
/// properties in schema order, so the comment can come (and stream) before the board.
public indirect enum OrderedJSON: Sendable {
    case object([(String, OrderedJSON)])
    case array([OrderedJSON])
    case string(String)
    case int(Int)
    case bool(Bool)

    public var text: String {
        switch self {
        case .object(let kv): return "{" + kv.map { Self.quote($0.0) + ":" + $0.1.text }.joined(separator: ",") + "}"
        case .array(let a): return "[" + a.map(\.text).joined(separator: ",") + "]"
        case .string(let s): return Self.quote(s)
        case .int(let i): return String(i)
        case .bool(let b): return b ? "true" : "false"
        }
    }

    static func quote(_ s: String) -> String {
        (try? JSONSerialization.data(withJSONObject: s, options: [.fragmentsAllowed]))
            .flatMap { String(data: $0, encoding: .utf8) } ?? "\"\""
    }

    static func strings(_ a: [String]) -> OrderedJSON { .array(a.map { .string($0) }) }
}

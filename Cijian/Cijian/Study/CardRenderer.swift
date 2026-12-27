import Foundation

enum CardRenderer {
    static func render(
        template: String,
        fields: [String: String],
        frontSide: String?,
        ordinal: Int,
        isCloze: Bool
    ) -> String {
        var html = template
        if let frontSide {
            html = html.replacingOccurrences(of: "{{FrontSide}}", with: frontSide)
        }
        html = applyConditionals(html, fields: fields)
        html = replaceFields(html, fields: fields, ordinal: ordinal, isCloze: isCloze)
        html = replaceSounds(html)
        return html
    }

    static func fieldMap(names: [String], values: [String]) -> [String: String] {
        var map: [String: String] = [:]
        for (index, name) in names.enumerated() {
            map[name] = index < values.count ? values[index] : ""
        }
        return map
    }

    private static func applyConditionals(_ input: String, fields: [String: String]) -> String {
        var html = input
        let positive = try! NSRegularExpression(pattern: #"\{\{#([^}]+)\}\}([\s\S]*?)\{\{/\1\}\}"#)
        let negative = try! NSRegularExpression(pattern: #"\{\{\^([^}]+)\}\}([\s\S]*?)\{\{/\1\}\}"#)
        html = replaceBlocks(html, regex: positive, fields: fields, keepWhenFilled: true)
        html = replaceBlocks(html, regex: negative, fields: fields, keepWhenFilled: false)
        return html
    }

    private static func replaceBlocks(
        _ input: String,
        regex: NSRegularExpression,
        fields: [String: String],
        keepWhenFilled: Bool
    ) -> String {
        var html = input
        while true {
            let range = NSRange(html.startIndex..<html.endIndex, in: html)
            guard let match = regex.firstMatch(in: html, range: range),
                  let whole = Range(match.range, in: html),
                  let nameRange = Range(match.range(at: 1), in: html),
                  let bodyRange = Range(match.range(at: 2), in: html) else {
                break
            }
            let name = String(html[nameRange]).trimmingCharacters(in: .whitespaces)
            let filled = !(fields[name] ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            let replacement = (filled == keepWhenFilled) ? String(html[bodyRange]) : ""
            html.replaceSubrange(whole, with: replacement)
        }
        return html
    }

    private static func replaceFields(
        _ input: String,
        fields: [String: String],
        ordinal: Int,
        isCloze: Bool
    ) -> String {
        let regex = try! NSRegularExpression(pattern: #"\{\{([^}]+)\}\}"#)
        let ns = input as NSString
        let matches = regex.matches(in: input, range: NSRange(location: 0, length: ns.length))
        var result = input
        for match in matches.reversed() {
            guard let whole = Range(match.range, in: result),
                  let innerRange = Range(match.range(at: 1), in: result) else { continue }
            let token = String(result[innerRange]).trimmingCharacters(in: .whitespaces)
            if token == "FrontSide" { continue }
            let parts = token.split(separator: ":").map(String.init)
            let fieldName = parts.last ?? token
            let filters = parts.dropLast()
            var value = fields[fieldName] ?? ""
            if isCloze || filters.contains("cloze") || fieldName.lowercased().contains("text") {
                value = renderCloze(value, ordinal: ordinal, answerSide: filters.contains("cloze-only") ? false : true)
            }
            if filters.contains("text") {
                value = stripHTML(value)
            }
            result.replaceSubrange(whole, with: value)
        }
        return result
    }

    private static func renderCloze(_ text: String, ordinal: Int, answerSide: Bool) -> String {
        let regex = try! NSRegularExpression(pattern: #"\{\{c(\d+)::(.*?)(?:::(.*?))?\}\}"#, options: [.dotMatchesLineSeparators])
        let ns = text as NSString
        let matches = regex.matches(in: text, range: NSRange(location: 0, length: ns.length))
        var result = text
        for match in matches.reversed() {
            guard let whole = Range(match.range, in: result),
                  let numRange = Range(match.range(at: 1), in: result),
                  let bodyRange = Range(match.range(at: 2), in: result) else { continue }
            let number = Int(result[numRange]) ?? 0
            let body = String(result[bodyRange])
            let hint: String
            if match.range(at: 3).location != NSNotFound, let hintRange = Range(match.range(at: 3), in: result) {
                hint = String(result[hintRange])
            } else {
                hint = ""
            }
            let replacement: String
            if number == ordinal + 1 {
                if answerSide {
                    replacement = "<span class=\"cloze\">\(body)</span>"
                } else {
                    let shown = hint.isEmpty ? "[...]" : "[\(hint)]"
                    replacement = "<span class=\"cloze\">\(shown)</span>"
                }
            } else {
                replacement = body
            }
            result.replaceSubrange(whole, with: replacement)
        }
        return result
    }

    static func soundFiles(in html: String) -> [String] {
        let regex = try! NSRegularExpression(pattern: #"data-sound="([^"]+)""#)
        let ns = html as NSString
        return regex.matches(in: html, range: NSRange(location: 0, length: ns.length)).compactMap { match in
            guard let range = Range(match.range(at: 1), in: html) else { return nil }
            return String(html[range])
                .replacingOccurrences(of: "&quot;", with: "\"")
                .replacingOccurrences(of: "&amp;", with: "&")
        }
    }

    private static func replaceSounds(_ html: String) -> String {
        let regex = try! NSRegularExpression(pattern: #"\[sound:([^\]]+)\]"#)
        let ns = html as NSString
        let matches = regex.matches(in: html, range: NSRange(location: 0, length: ns.length))
        var result = html
        for match in matches.reversed() {
            guard let whole = Range(match.range, in: result),
                  let nameRange = Range(match.range(at: 1), in: result) else { continue }
            let name = String(result[nameRange])
            let escaped = name
                .replacingOccurrences(of: "&", with: "&amp;")
                .replacingOccurrences(of: "\"", with: "&quot;")
            // WKWebView often cannot play local audio files, so the card only shows a replay button.
            result.replaceSubrange(
                whole,
                with: "<a class=\"replay-button\" href=\"#\" data-sound=\"\(escaped)\" draggable=\"false\">▶</a>"
            )
        }
        return result
    }

    private static func stripHTML(_ value: String) -> String {
        value.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
    }

    static func document(body: String, css: String, night: Bool) -> String {
        let background = night ? "#111418" : "#f7f4ee"
        let text = night ? "#f3f0e8" : "#1d1a16"
        let safeBody = stripRemoteResources(body)
        let safeCSS = stripRemoteResources(css)
        return """
        <!doctype html>
        <html>
        <head>
        <meta name="viewport" content="width=device-width, initial-scale=1, maximum-scale=1">
        <style>
        html, body { margin: 0; padding: 0; background: \(background); color: \(text); }
        body { font: 20px/1.55 -apple-system, BlinkMacSystemFont, "PingFang SC", sans-serif; padding: 20px; }
        img, video { max-width: 100%; height: auto; }
        .cloze { font-weight: 700; color: #2f6fed; }
        .replay-button {
            display: inline-flex; align-items: center; justify-content: center;
            width: 28px; height: 28px; margin: 0 4px; border-radius: 50%;
            background: #2f6fed; color: #fff; text-decoration: none; font-size: 13px;
        }
        \(safeCSS)
        </style>
        </head>
        <body class="card">\(safeBody)</body>
        </html>
        """
    }

    private static func stripRemoteResources(_ input: String) -> String {
        var text = input
        let patterns = [
            #"(?i)\s(?:src|href|poster|srcset)\s*=\s*(['"])\s*(?:https?:)?//[^'"]*\1"#,
            #"(?i)url\(\s*(['"]?)(?:https?:)?//[^)]*\)"#
        ]
        for pattern in patterns {
            text = text.replacingOccurrences(of: pattern, with: "", options: .regularExpression)
        }
        return text
    }
}

import CoreGraphics

/// How the strip title is set: the lines to draw and the one font size they all share.
struct CaptionTitleLayout: Equatable, Sendable {
    let lines: [String]
    let fontSize: CGFloat
}

/// Pure line fitting for the strip title. The admin's line breaks are kept; the size shrinks
/// (down to the minimum) until the widest line fits; a line still too wide then wraps at a word;
/// anything past the line limit is folded into the last line and cut with an ellipsis.
enum CaptionTitleFitter {
    /// Width of `text` at `fontSize`. Injected so the rules can be tested without fonts.
    typealias Measure = (_ text: String, _ fontSize: CGFloat) -> CGFloat

    static let ellipsis = "…"

    static func fit(
        lines: [String],
        maxWidth: CGFloat,
        baseSize: CGFloat = Constants.Strip.eventNameFontSize,
        minSize: CGFloat = Constants.Strip.eventNameMinFontSize,
        maxLines: Int = Constants.Strip.maxTitleLines,
        measure: Measure
    ) -> CaptionTitleLayout {
        let widest = lines.map { measure($0, baseSize) }.max() ?? 0
        guard widest > 0, maxWidth > 0 else { return CaptionTitleLayout(lines: lines, fontSize: baseSize) }
        let size = widest <= maxWidth ? baseSize : max(minSize, (baseSize * maxWidth / widest).rounded(.down))
        func fits(_ text: String) -> Bool { measure(text, size) <= maxWidth }
        let wrapped = lines.flatMap { wrap($0, fits: fits) }
        let limited = limit(wrapped, to: max(maxLines, 1))
        return CaptionTitleLayout(lines: limited.map { truncate($0, fits: fits) }, fontSize: size)
    }

    /// Greedy word wrap. A single word wider than the line is left whole (it is truncated later).
    private static func wrap(_ line: String, fits: (String) -> Bool) -> [String] {
        guard !fits(line) else { return [line] }
        var result: [String] = []
        var current = ""
        for word in line.split(separator: " ") {
            let candidate = current.isEmpty ? String(word) : current + " " + word
            if current.isEmpty || fits(candidate) {
                current = candidate
            } else {
                result.append(current)
                current = String(word)
            }
        }
        if !current.isEmpty { result.append(current) }
        return result
    }

    private static func limit(_ lines: [String], to maxLines: Int) -> [String] {
        guard lines.count > maxLines else { return lines }
        let kept = lines.prefix(maxLines - 1)
        let overflow = lines.dropFirst(maxLines - 1).joined(separator: " ")
        return Array(kept) + [overflow]
    }

    private static func truncate(_ line: String, fits: (String) -> Bool) -> String {
        guard !fits(line) else { return line }
        var kept = line
        while !kept.isEmpty {
            kept.removeLast()
            let candidate = kept.trimmingCharacters(in: .whitespaces) + ellipsis
            if fits(candidate) { return candidate }
        }
        return ellipsis
    }
}

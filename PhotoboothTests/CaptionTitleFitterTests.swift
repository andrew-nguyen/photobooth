import CoreGraphics
import Testing
@testable import Photobooth

/// Each character is `fontSize / 2` wide, so widths are easy to reason about.
struct CaptionTitleFitterTests {
    private let measure: CaptionTitleFitter.Measure = { text, size in CGFloat(text.count) * size / 2 }

    private func fit(_ lines: [String], maxWidth: CGFloat = 400) -> CaptionTitleLayout {
        CaptionTitleFitter.fit(lines: lines, maxWidth: maxWidth, baseSize: 80, minSize: 40, maxLines: 3, measure: measure)
    }

    @Test func shortTitleKeepsBaseSizeAndLines() {
        #expect(fit(["Gala", "Night"]) == CaptionTitleLayout(lines: ["Gala", "Night"], fontSize: 80))
    }

    @Test func widestLineSetsOneSharedSmallerSize() {
        // 16 characters at 80 are 640 wide; 400/640 of 80 is 50.
        let layout = fit(["Hi", "Sixteen chars ok"])
        #expect(layout.fontSize == 50)
        #expect(layout.lines == ["Hi", "Sixteen chars ok"])
    }

    @Test func lineTooWideAtMinimumSizeWrapsAtAWord() {
        // At the minimum size (40) a line holds 20 characters.
        let layout = fit(["Grandma and Grandpa's Anniversary"])
        #expect(layout.fontSize == 40)
        #expect(layout.lines == ["Grandma and", "Grandpa's", "Anniversary"])
    }

    @Test func linesPastTheLimitFoldIntoTheLastLineWithAnEllipsis() {
        let layout = fit(["One", "Two", "Three", "Four five six seven eight nine"])
        #expect(layout.lines.count == 3)
        #expect(layout.lines.prefix(2) == ["One", "Two"])
        #expect(layout.lines[2].hasPrefix("Three Four"))
        #expect(layout.lines[2].hasSuffix(CaptionTitleFitter.ellipsis))
        #expect(measure(layout.lines[2], layout.fontSize) <= 400)
    }

    @Test func oneUnbreakableWordIsTruncated() {
        let layout = fit(["Supercalifragilisticexpialidocious"])
        #expect(layout.lines.count == 1)
        #expect(layout.lines[0].hasSuffix(CaptionTitleFitter.ellipsis))
        #expect(measure(layout.lines[0], layout.fontSize) <= 400)
    }

    @Test func noLinesIsNotAnError() {
        #expect(fit([]) == CaptionTitleLayout(lines: [], fontSize: 80))
    }
}

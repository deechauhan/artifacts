import Testing
@testable import DesignSystem

/// Every ink you can choose stays readable: as text on every paper, under white or dark text on
/// a button, and behind text and the collections' inks as a wash. Light and dark both.
struct AccentInkTests {
    private var paperTokens: [ColorToken] {
        [Palette.background, Palette.surface, Palette.surfaceRaised, Palette.keepsakePaper, Palette.saffronWash]
    }

    @Test(arguments: AccentInk.allCases)
    func theInkIsReadableOnEveryPaper(ink: AccentInk) {
        for paper in paperTokens + [ink.wash] {
            #expect(ink.brand.light.contrastRatio(with: paper.light) >= 4.5, "\(ink) on \(paper.name), light")
            #expect(ink.brand.dark.contrastRatio(with: paper.dark) >= 4.5, "\(ink) on \(paper.name), dark")
        }
        #expect(Palette.onBrand.light.contrastRatio(with: ink.brand.light) >= 4.5, "text on \(ink) buttons, light")
        #expect(Palette.onBrand.dark.contrastRatio(with: ink.brand.dark) >= 4.5, "text on \(ink) buttons, dark")
    }

    @Test(arguments: AccentInk.allCases)
    func textAndCollectionInksAreReadableOnItsWash(ink: AccentInk) {
        let tokens = [Palette.textPrimary, Palette.textSecondary] + CollectionAccent.allCases.map(\.token)
        for token in tokens {
            #expect(token.light.contrastRatio(with: ink.wash.light) >= 4.5, "\(token.name) on \(ink) wash, light")
            #expect(token.dark.contrastRatio(with: ink.wash.dark) >= 4.5, "\(token.name) on \(ink) wash, dark")
        }
    }

    @Test func plumIsTheDefaultAndTheInksHaveNames() {
        #expect(AccentInk.allCases.first == .plum)
        #expect(Set(AccentInk.allCases.map(\.title)).count == AccentInk.allCases.count)
        #expect(AccentInk.plum.brand == ColorToken("brand", light: "#6B2D8C", dark: "#C9A3EC"))
    }
}

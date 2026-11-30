import Foundation
import Testing
@testable import Sources

/// Pictures from Wikimedia Commons (#282): the item found, its files, their credits.
struct WikimediaPicturesTests {
    private func json(_ text: String) -> Data {
        Data(text.utf8)
    }

    /// Answers each step of finding Japan's flag and image.
    private func japan() -> FakeHTTP {
        FakeHTTP { request in
            let url = request.url?.absoluteString ?? ""
            if url.contains("list=search") {
                return (Data(#"{"query":{"search":[{"title":"Q17"}]}}"#.utf8), 200)
            }
            if url.contains("wbgetentities") {
                return (Data(#"""
                {"entities":{"Q17":{"claims":{
                  "P18":[{"mainsnak":{"datavalue":{"value":"Mount Fuji.jpg"}}}],
                  "P41":[{"mainsnak":{"datavalue":{"value":"Flag of Japan.svg"}}}],
                  "P1082":[{"mainsnak":{"datavalue":{"value":{"amount":"+1"}}}}]
                }}}}
                """#.utf8), 200)
            }
            return (Data(#"""
            {"query":{"pages":{
              "1":{"title":"File:Mount Fuji.jpg",
                "imageinfo":[{"thumburl":"https://upload.wikimedia.org/fuji-800.jpg",
                "descriptionurl":"https://commons.wikimedia.org/wiki/File:Mount_Fuji.jpg",
                "extmetadata":{"Artist":{"value":"<a href=\"x\">Jane &amp; Co</a>"},
                  "LicenseShortName":{"value":"CC BY-SA 4.0"}}}]},
              "2":{"title":"File:Flag of Japan.svg","imageinfo":[{"thumburl":"https://upload.wikimedia.org/flag-800.png",
                "descriptionurl":"https://commons.wikimedia.org/wiki/File:Flag_of_Japan.svg",
                "extmetadata":{"LicenseShortName":{"value":"Public domain"}}}]}
            }}}
            """#.utf8), 200)
        }
    }

    @Test func aCountryIsFoundByItsCodeWithCreditedPictures() async throws {
        let http = japan()
        let pictures = try await WikimediaPictures(http: http).pictures(for: .country("jp"))
        #expect(pictures.map(\.role) == [.image, .flag])
        let fuji = try #require(pictures.first)
        #expect(fuji.author == "Jane & Co")
        #expect(fuji.licence == "CC BY-SA 4.0")
        #expect(fuji.credit == "Picture: Jane & Co, CC BY-SA 4.0, Wikimedia Commons")
        #expect(pictures.last?.author == "Unknown author")
        // Looked up by its ISO code, never a name.
        #expect(http.requests.first?.url?.absoluteString.contains("haswbstatement:P297%3DJP") == true
            || http.requests.first?.url?.absoluteString.contains("haswbstatement:P297=JP") == true)
        #expect(http.requests.allSatisfy { $0.value(forHTTPHeaderField: "User-Agent") == WikimediaPictures.userAgent })
    }

    @Test func nothingFoundIsNoPictures() async throws {
        let http = FakeHTTP { _ in (Data(#"{"query":{"search":[]}}"#.utf8), 200) }
        #expect(try await WikimediaPictures(http: http).pictures(for: .airline("ZZ")).isEmpty)
    }

    @Test func creditsAreTheWordsAlone() {
        #expect(WikimediaPictures.plainText("<span><a href=\"u\">A. Person</a></span>") == "A. Person")
        #expect(WikimediaPictures.plainText("  ") == nil)
        #expect(WikimediaPictures.plainText(nil) == nil)
    }
}

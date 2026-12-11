import Foundation
import Testing
@testable import Photobooth

struct BackdropManifestTests {
    @Test func parsesValidEntries() throws {
        let json = """
        [{ "id": "christmas-snow", "name": "Snowy Christmas", "category": "holidays", "file": "backdrop-christmas-snow.jpg" },
         { "id": "balloons", "name": "Balloons", "category": "birthday", "file": "backdrop-balloons.jpg" }]
        """
        let backdrops = try BackdropManifest.parse(Data(json.utf8))
        #expect(backdrops == [
            Backdrop(id: "christmas-snow", name: "Snowy Christmas", category: .holidays,
                     source: .bundled(fileName: "backdrop-christmas-snow.jpg")),
            Backdrop(id: "balloons", name: "Balloons", category: .birthday, source: .bundled(fileName: "backdrop-balloons.jpg")),
        ])
    }

    @Test func skipsBadEntries() throws {
        let json = """
        [{ "id": "ok", "name": "OK", "category": "anniversary", "file": "ok.jpg" },
         { "id": "bad-cat", "name": "X", "category": "weddings", "file": "x.jpg" },
         { "id": "custom-cat", "name": "X", "category": "custom", "file": "x.jpg" },
         { "id": "", "name": "X", "category": "holidays", "file": "x.jpg" },
         { "id": "missing", "name": "X", "category": "holidays", "file": "missing.jpg" },
         { "id": "ok", "name": "Duplicate", "category": "holidays", "file": "ok.jpg" }]
        """
        let backdrops = try BackdropManifest.parse(Data(json.utf8)) { $0 != "missing.jpg" }
        #expect(backdrops.map(\.id) == ["ok"])
    }

    @Test func malformedJSONThrows() {
        #expect(throws: BackdropManifest.ParseError.malformedJSON) {
            try BackdropManifest.parse(Data("{ nope".utf8))
        }
    }
}

@MainActor
struct BackdropLibraryTests {
    let resourceDir = makeTemporaryDirectory()
    let customDir = makeTemporaryDirectory()

    private func library() -> DefaultBackdropLibrary {
        DefaultBackdropLibrary(
            resources: DirectoryBackdropResources(directory: resourceDir),
            customStore: CustomBackdropStore(directory: customDir))
    }

    private func writeManifest(_ json: String, files: [String]) throws {
        try FileManager.default.createDirectory(at: resourceDir, withIntermediateDirectories: true)
        try Data(json.utf8).write(to: resourceDir.appendingPathComponent("backdrops.json"))
        for file in files {
            try ImageTestSupport.jpeg(size: CGSize(width: 30, height: 40)).write(to: resourceDir.appendingPathComponent(file))
        }
    }

    @Test func fallsBackToGradientWithoutManifest() throws {
        let library = library()
        #expect(library.backdrops == [.builtInFallback])
        #expect(library.defaultBackdrop == .builtInFallback)
        let image = try #require(library.ciImage(for: Constants.Backdrops.fallbackID))
        #expect(image.extent == CGRect(x: 0, y: 0, width: 1536, height: 2048))
        #expect(library.uiImage(for: Constants.Backdrops.fallbackID)?.size == CGSize(width: 1536, height: 2048))
    }

    @Test func fallsBackToGradientWithMalformedManifest() throws {
        try writeManifest("garbage", files: [])
        #expect(library().backdrops == [.builtInFallback])
    }

    @Test func loadsBundledBackdropsAndImages() throws {
        try writeManifest(#"[{ "id": "a", "name": "A", "category": "holidays", "file": "backdrop-a.jpg" }]"#,
                          files: ["backdrop-a.jpg"])
        let library = library()
        #expect(library.backdrops.map(\.id) == ["a"])
        #expect(library.ciImage(for: "a")?.extent.size == CGSize(width: 30, height: 40))
        #expect(library.uiImage(for: "a") != nil)
        #expect(library.ciImage(for: "nope") == nil)
        #expect(library.backdrops(matching: .birthday).isEmpty)
        #expect(throws: BackdropLibraryError.notDeletable) { try library.deleteCustom(id: "a") }
    }

    @Test func importDownscalesPersistsAndDeletes() throws {
        let library = library()
        let imported = try library.importImage(data: ImageTestSupport.jpeg(size: CGSize(width: 3000, height: 4000)), name: nil)
        #expect(imported.category == .custom)
        #expect(imported.name == "My Backdrop 1")
        #expect(library.backdrops(matching: .mine).contains(imported))
        let image = try #require(library.ciImage(for: imported.id))
        #expect(max(image.extent.width, image.extent.height) == 2048)

        let reopened = self.library()
        #expect(reopened.backdrop(id: imported.id) == imported)

        try reopened.deleteCustom(id: imported.id)
        #expect(reopened.backdrop(id: imported.id) == nil)
        #expect(self.library().backdrop(id: imported.id) == nil)
    }

    @Test func importRejectsNonImageData() {
        #expect(throws: BackdropLibraryError.unreadableImage) {
            try library().importImage(data: Data("not an image".utf8), name: "x")
        }
    }

    @Test func deleteUnknownThrows() {
        #expect(throws: BackdropLibraryError.notFound) { try library().deleteCustom(id: "ghost") }
    }
}

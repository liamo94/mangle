import Foundation
import Testing
@testable import Mangle

@Suite struct OpenedFileTests {
    @Test func decodesUTF8AndRemembersItsBOM() {
        #expect(OpenedFile.decode(Data("héllo".utf8))! == ("héllo", .utf8))
        let withBOM = OpenedFile.decode(Data([0xEF, 0xBB, 0xBF] + Array("hi".utf8)))!
        #expect(withBOM == ("hi", FileEncoding(encoding: .utf8, hasBOM: true)))
    }

    @Test func decodesUTF16WithABOM() {
        let data = Data([0xFF, 0xFE]) + "hé".data(using: .utf16LittleEndian)!
        #expect(OpenedFile.decode(data)! == ("hé", FileEncoding(encoding: .utf16LittleEndian, hasBOM: true)))
    }

    @Test func fallsBackToWindows1252() {
        // "café" in Windows-1252: 0xE9 alone isn't valid UTF-8.
        #expect(OpenedFile.decode(Data([0x63, 0x61, 0x66, 0xE9]))! == ("café", FileEncoding(encoding: .windowsCP1252)))
    }

    @Test func rejectsBinary() {
        #expect(OpenedFile.decode(Data([0x89, 0x50, 0x4E, 0x47, 0x00, 0x01])) == nil)
    }

    @Test func encodingRoundTrips() {
        let files: [Data] = [
            Data("plain {\n}\r\n".utf8),
            Data([0xEF, 0xBB, 0xBF] + Array("bom".utf8)),
            Data([0xFE, 0xFF]) + "big é".data(using: .utf16BigEndian)!,
            Data([0x63, 0x61, 0x66, 0xE9]),
        ]
        for data in files {
            let (text, encoding) = OpenedFile.decode(data)!
            let saved = OpenedFile.encode(text, as: encoding)
            #expect(saved.data == data)
            #expect(saved.encoding == encoding)
        }
    }

    @Test func textTheEncodingCantHoldIsSavedAsUTF8() {
        let saved = OpenedFile.encode("café ☕️", as: FileEncoding(encoding: .windowsCP1252))
        #expect(saved.encoding == .utf8)
        #expect(saved.data == Data("café ☕️".utf8))
    }

    @Test func writeReplacesTheFile() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("a.json")
        try Data("old, and longer".utf8).write(to: file)
        try OpenedFile.write(Data("new".utf8), to: file)
        #expect(try Data(contentsOf: file) == Data("new".utf8))
        #expect(try OpenedFile.read(file).text == "new")
    }

    @Test func writeCreatesANewFile() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("Untitled.md")
        try OpenedFile.write(Data("# notes".utf8), to: file)
        #expect(try Data(contentsOf: file) == Data("# notes".utf8))
    }

    @Test func onlyPermissionErrorsFallBackToWritingInPlace() {
        #expect(OpenedFile.isPermissionError(CocoaError(.fileWriteNoPermission)))
        #expect(OpenedFile.isPermissionError(NSError(domain: NSCocoaErrorDomain, code: 4,
            userInfo: [NSUnderlyingErrorKey: POSIXError(.EPERM)])))
        #expect(!OpenedFile.isPermissionError(CocoaError(.fileWriteOutOfSpace)))
        #expect(!OpenedFile.isPermissionError(POSIXError(.ENOSPC)))
    }

    @Test func aSymlinkIsDatedAndWrittenByItsTarget() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let target = directory.appendingPathComponent("real.txt")
        let link = directory.appendingPathComponent("link.txt")
        try Data("a".utf8).write(to: target)
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: target)
        let later = Date(timeIntervalSinceNow: 3600)
        try FileManager.default.setAttributes([.modificationDate: later], ofItemAtPath: target.path)
        #expect(OpenedFile.modificationDate(of: link).map { abs($0.timeIntervalSince(later)) < 1 } == true)
        try OpenedFile.write(Data("b".utf8), to: link)
        #expect(try Data(contentsOf: target) == Data("b".utf8))
        #expect(try FileManager.default.destinationOfSymbolicLink(atPath: link.path) == target.path)
    }

    @Test func languageComesFromTheExtension() {
        #expect(OpenedFile.language(forExtension: "JSON") == "json")
        #expect(OpenedFile.language(forExtension: "tsx") == "typescript")
        #expect(OpenedFile.language(forExtension: "yml") == "yaml")
        #expect(OpenedFile.language(forExtension: "txt") == nil)
        #expect(OpenedFile.language(forExtension: "") == nil)
    }

    @MainActor @Test func everyLanguageIsOneTheEditorKnows() {
        let known = Set(EditorView.languages.map(\.id))
        let exts = ["sh", "c", "cpp", "css", "diff", "graphql", "go", "html", "java", "js", "json",
                    "kt", "less", "md", "pl", "php", "py", "rb", "rs", "scss", "sql", "swift", "ts", "yaml"]
        for ext in exts {
            let language = OpenedFile.language(forExtension: ext)
            #expect(language.map(known.contains) == true, "\(ext) → \(language ?? "nil")")
        }
    }
}

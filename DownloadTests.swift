import Foundation

@main
struct DownloadTests {
    static func main() async throws {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: dir, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: dir) }
        let existing = dir.appendingPathComponent("IMG.mov")
        try Data([0]).write(to: existing)
        func file(_ name: String, _ size: Int? = 3) -> OriginalFile {
            OriginalFile(name: name, size: size) { try Data([1,2,3]).write(to: $0) }
        }
        let pair = [file("IMG.heic"), file("IMG.mov", nil)]
        let result = try await OriginalFile.copy(pair, to: dir)
        precondition(result.map(\.lastPathComponent) == ["IMG (2).heic", "IMG (2).mov"])
        let original = try Data(contentsOf: existing)
        precondition(original == Data([0]))
        for url in result {
            let bytes = try Data(contentsOf: url)
            precondition(bytes == Data([1,2,3]))
        }
        do {
            _ = try await OriginalFile.copy([file("bad.jpg"), file("bad.mov", 42)], to: dir)
            fatalError("accepted incomplete pair")
        } catch DownloadError.incomplete {}
        let contents = try fm.contentsOfDirectory(atPath: dir.path)
        precondition(contents.count == 3)
        let more = try await OriginalFile.copy([file("../file.jpg"), file("IMG.mov")], to: dir)
        precondition(more[0].deletingLastPathComponent().path == dir.path && more[1].lastPathComponent == "IMG (3).mov")
        print("Download tests passed")
    }
}

import CryptoKit
import Foundation
import Testing
@testable import FireflyCore

struct ChecksumVerifierTests {
    let emptyHash = "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"

    @Test func parsesManifestAndMatchesOnlyUnambiguousNames() {
        let manifest = "\(emptyHash.uppercased())  dir/File One.zip\r\n\(emptyHash) *Firefly.zip\r\nbad  ignored.zip"
        #expect(ChecksumVerifier.parse(manifest) == ["dir/File One.zip": emptyHash, "Firefly.zip": emptyHash])
        #expect(ChecksumVerifier.expectedHash(for: "File One.zip", in: manifest) == emptyHash)
        let ambiguous = manifest + "\n\(emptyHash) *other/File One.zip"
        #expect(ChecksumVerifier.expectedHash(for: "File One.zip", in: ambiguous) == nil)
        #expect(ChecksumVerifier.expectedHash(for: "dir/File One.zip", in: ambiguous) == emptyHash)
        #expect(ChecksumVerifier.expectedHash(for: "Firefly.zip", in: manifest + "\n\(String(repeating: "a", count: 64)) *Firefly.zip") == nil)
    }

    @Test func verifiesDataAndStreamsMultiChunkFiles() throws {
        #expect(ChecksumVerifier.verify(data: Data(), expected: emptyHash.uppercased()))
        #expect(!ChecksumVerifier.verify(data: Data([1]), expected: emptyHash))
        let directory = try TemporaryDirectory()
        let file = directory.url.appendingPathComponent("archive")
        let data = Data(repeating: 42, count: 1_048_579)
        try data.write(to: file)
        let hash = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        #expect(try ChecksumVerifier.verify(fileURL: file, expected: hash))
        #expect(try !ChecksumVerifier.verify(fileURL: file, expected: emptyHash))
        try FileManager.default.removeItem(at: file)
        #expect(throws: (any Error).self) { try ChecksumVerifier.verify(fileURL: file, expected: hash) }
    }
}


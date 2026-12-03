import Foundation
import CryptoKit

public enum ChecksumVerifier {
    public static func parse(_ text: String) -> [String: String] {
        var result: [String: String] = [:]
        for line in text.split(whereSeparator: \.isNewline) {
            let parts = line.split(maxSplits: 1, whereSeparator: \.isWhitespace)
            guard parts.count == 2, parts[0].count == 64,
                  parts[0].allSatisfy({ $0.isASCII && $0.isHexDigit }) else { continue }
            var filename = String(parts[1]).trimmingCharacters(in: .whitespaces)
            if filename.hasPrefix("*") { filename.removeFirst() }
            guard !filename.isEmpty else { continue }
            let hash = parts[0].lowercased()
            if let previous = result[filename], previous != hash { return [:] }
            result[filename] = hash
        }
        return result
    }

    public static func expectedHash(for filename: String, in text: String) -> String? {
        let entries = parse(text)
        if let exact = entries[filename] { return exact }
        let matches = entries.filter {
            URL(fileURLWithPath: $0.key).lastPathComponent == URL(fileURLWithPath: filename).lastPathComponent
        }
        guard matches.count == 1 else { return nil }
        return matches.first?.value
    }

    public static func verify(data: Data, expected: String) -> Bool {
        hex(SHA256.hash(data: data)) == expected.lowercased()
    }

    public static func verify(fileURL: URL, expected: String) throws -> Bool {
        let handle = try FileHandle(forReadingFrom: fileURL)
        defer { try? handle.close() }
        var hash = SHA256()
        while let chunk = try handle.read(upToCount: 1_048_576), !chunk.isEmpty { hash.update(data: chunk) }
        return hex(hash.finalize()) == expected.lowercased()
    }

    private static func hex(_ digest: SHA256.Digest) -> String {
        digest.map { String(format: "%02x", $0) }.joined()
    }
}

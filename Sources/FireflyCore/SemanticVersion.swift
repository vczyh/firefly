import Foundation

public struct SemanticVersion: Comparable, Equatable, Sendable, CustomStringConvertible {
    public let major: Int, minor: Int, patch: Int
    public let prerelease: [String]
    public let buildMetadata: String?
    public var description: String {
        "\(major).\(minor).\(patch)" + (prerelease.isEmpty ? "" : "-" + prerelease.joined(separator: ".")) + (buildMetadata.map { "+" + $0 } ?? "")
    }
    public static func == (a: Self, b: Self) -> Bool {
        a.major == b.major && a.minor == b.minor && a.patch == b.patch && a.prerelease == b.prerelease
    }
    public init?(_ input: String) {
        let s = input.hasPrefix("v") ? String(input.dropFirst()) : input
        guard s.range(of: #"^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)(-[0-9A-Za-z-]+(\.[0-9A-Za-z-]+)*)?(\+[0-9A-Za-z-]+(\.[0-9A-Za-z-]+)*)?\z"#, options: .regularExpression) != nil else { return nil }
        buildMetadata = s.split(separator: "+", maxSplits: 1).dropFirst().first.map(String.init)
        let base = s.split(separator: "+")[0].split(separator: "-", maxSplits: 1)
        let nums = base[0].split(separator: ".").compactMap { Int($0) }
        guard nums.count == 3 else { return nil }
        major = nums[0]
        minor = nums[1]
        patch = nums[2]
        prerelease = base.count > 1 ? base[1].split(separator: ".").map(String.init) : []
        guard !prerelease.contains(where: { $0.allSatisfy(\.isNumber) && $0.count > 1 && $0.first == "0" }) else { return nil }
    }
    public static func < (a: Self, b: Self) -> Bool {
        if a.major != b.major { return a.major < b.major }
        if a.minor != b.minor { return a.minor < b.minor }
        if a.patch != b.patch { return a.patch < b.patch }
        if a.prerelease.isEmpty { return false }
        if b.prerelease.isEmpty { return true }
        for (x, y) in zip(a.prerelease, b.prerelease) where x != y {
            let xn = x.allSatisfy(\.isNumber), yn = y.allSatisfy(\.isNumber)
            if xn && yn { return x.count == y.count ? x < y : x.count < y.count }
            if xn != yn { return xn }
            return x < y
        }
        return a.prerelease.count < b.prerelease.count
    }
}

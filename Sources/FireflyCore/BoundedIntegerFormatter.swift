import Foundation

public final class BoundedIntegerFormatter: Formatter {
    public var maximum: Int
    public let zeroPadWidth: Int

    public init(maximum: Int, zeroPadWidth: Int) {
        self.maximum = maximum
        self.zeroPadWidth = zeroPadWidth
        super.init()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    public func integer(from string: String) -> Int? {
        guard string.utf8.count <= 2, string.utf8.allSatisfy({ (48...57).contains($0) }),
              let number = Int(string), number <= maximum else { return nil }
        return number
    }

    public func permitsReplacement(in draft: String, range: NSRange, with replacement: String) -> Bool {
        guard let range = Range(range, in: draft) else { return false }
        let updated = draft.replacingCharacters(in: range, with: replacement)
        return updated.isEmpty || integer(from: updated) != nil
    }

    public override func isPartialStringValid(
        _ partialStringPtr: AutoreleasingUnsafeMutablePointer<NSString>,
        proposedSelectedRange: NSRangePointer?, originalString: String, originalSelectedRange: NSRange,
        errorDescription: AutoreleasingUnsafeMutablePointer<NSString?>?
    ) -> Bool {
        let partial = partialStringPtr.pointee as String
        return partial.isEmpty || integer(from: partial) != nil
    }

    public override func string(for obj: Any?) -> String? {
        guard let number = obj as? Int else { return nil }
        let digits = String(number)
        return String(repeating: "0", count: max(0, zeroPadWidth - digits.count)) + digits
    }

    public override func getObjectValue(
        _ obj: AutoreleasingUnsafeMutablePointer<AnyObject?>?, for string: String,
        errorDescription: AutoreleasingUnsafeMutablePointer<NSString?>?
    ) -> Bool {
        guard let number = integer(from: string) else { return false }
        obj?.pointee = NSNumber(value: number)
        return true
    }
}

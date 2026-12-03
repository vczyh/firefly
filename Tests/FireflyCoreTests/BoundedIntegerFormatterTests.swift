import Foundation
import Testing
@testable import FireflyCore

struct BoundedIntegerFormatterTests {
    private func accepts(_ string: String, with formatter: BoundedIntegerFormatter) -> Bool {
        var partial = string as NSString
        return formatter.isPartialStringValid(&partial, proposedSelectedRange: nil, originalString: "",
                                              originalSelectedRange: NSRange(location: 0, length: 0),
                                              errorDescription: nil)
    }

    @Test(arguments: ["-", "00-0-", "1a", "123", "24", "+5", " 5", "5 ", "5.", "０９", "９"])
    func rejectsInvalidHour(_ input: String) {
        let formatter = BoundedIntegerFormatter(maximum: 23, zeroPadWidth: 2)
        #expect(!accepts(input, with: formatter))
        #expect(!formatter.getObjectValue(nil, for: input, errorDescription: nil))
    }

    @Test(arguments: ["0", "00", "9", "09", "23"])
    func acceptsAndParsesHour(_ input: String) {
        let formatter = BoundedIntegerFormatter(maximum: 23, zeroPadWidth: 2)
        #expect(accepts(input, with: formatter))
        var object: AnyObject?
        let parsed = formatter.getObjectValue(&object, for: input, errorDescription: nil)
        #expect(parsed)
        #expect((object as? NSNumber)?.intValue == Int(input))
    }

    @Test func emptyIsValidOnlyDuringEditing() {
        let formatter = BoundedIntegerFormatter(maximum: 59, zeroPadWidth: 2)
        #expect(accepts("", with: formatter))
        #expect(!formatter.getObjectValue(nil, for: "", errorDescription: nil))
    }

    @Test func respectsCurrentMinuteLimit() {
        let formatter = BoundedIntegerFormatter(maximum: 59, zeroPadWidth: 0)
        #expect(accepts("59", with: formatter))
        #expect(!accepts("60", with: formatter))
        formatter.maximum = 0
        #expect(accepts("0", with: formatter))
        #expect(!accepts("1", with: formatter))
        #expect(!formatter.getObjectValue(nil, for: "59", errorDescription: nil))
    }

    @Test func formatsWithConfiguredWidth() {
        #expect(BoundedIntegerFormatter(maximum: 23, zeroPadWidth: 2).string(for: 9) == "09")
        #expect(BoundedIntegerFormatter(maximum: 24, zeroPadWidth: 0).string(for: 9) == "9")
    }

    @Test func validatesTheWholeProposedEditorChange() {
        let formatter = BoundedIntegerFormatter(maximum: 23, zeroPadWidth: 2)
        let all = NSRange(location: 0, length: 2)
        #expect(formatter.permitsReplacement(in: "21", range: all, with: "1"))
        #expect(formatter.permitsReplacement(in: "21", range: all, with: ""))
        #expect(formatter.permitsReplacement(in: "0", range: NSRange(location: 1, length: 0), with: "0"))
        #expect(!formatter.permitsReplacement(in: "21", range: NSRange(location: 1, length: 0), with: "1"))
        for text in ["-", "00-0-", "abc", "99", "123", "１"] {
            #expect(!formatter.permitsReplacement(in: "21", range: all, with: text))
        }
    }
}

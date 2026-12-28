import XCTest
@testable import TasklineCore

final class CaptureTextTests: XCTestCase {
    func testTypedReturnSubmitsWithoutNewline() {
        let end = CaptureText.singleLine(old: "revisar", new: "revisar\n")
        XCTAssertEqual(end.text, "revisar")
        XCTAssertTrue(end.submit)
        let middle = CaptureText.singleLine(old: "revisar hoje", new: "revisar\n hoje")
        XCTAssertEqual(middle.text, "revisar hoje")
        XCTAssertTrue(middle.submit)
    }

    func testPastedLinesBecomeSpacesWithoutSubmitting() {
        let pasted = CaptureText.singleLine(old: "", new: "linha um\nlinha dois\n")
        XCTAssertEqual(pasted.text, "linha um linha dois")
        XCTAssertFalse(pasted.submit)
    }

    func testPlainTextIsUntouched() {
        let plain = CaptureText.singleLine(old: "a", new: "ab ")
        XCTAssertEqual(plain.text, "ab ")
        XCTAssertFalse(plain.submit)
    }
}

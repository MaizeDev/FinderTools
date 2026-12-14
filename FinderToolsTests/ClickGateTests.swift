import XCTest
@testable import FinderTools

final class ClickGateTests: XCTestCase {
    func testOnlyUniqueMatchOnceWithinDeadline() {
        var gate = ClickGate()
        XCTAssertFalse(gate.accepts(0, now: 0))
        gate.click(now: 9, modified: false)
        let ticket = gate.generation
        XCTAssertFalse(gate.consume(ticket, now: 9.01, matches: 0))
        XCTAssertFalse(gate.consume(ticket, now: 9.02, matches: 2))
        XCTAssertTrue(gate.consume(ticket, now: 9.03, matches: 1))
        XCTAssertFalse(gate.consume(ticket, now: 9.04, matches: 1))
        XCTAssertFalse(gate.pending(ticket))
    }

    func testOptionAndLaterClicksCancelPendingWork() {
        var gate = ClickGate()
        gate.click(now: 1, modified: false)
        let ticket = gate.generation
        gate.click(now: 1.01, modified: true)
        XCTAssertFalse(gate.accepts(ticket, now: 1.02))
        XCTAssertFalse(gate.accepts(gate.generation, now: 1.02))
        gate.click(now: 1.03, modified: false)
        XCTAssertFalse(gate.accepts(ticket, now: 1.04))
        XCTAssertFalse(gate.accepts(gate.generation, now: 1.7))
    }
}

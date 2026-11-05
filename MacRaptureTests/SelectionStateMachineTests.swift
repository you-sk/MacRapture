import XCTest
@testable import MacRapture

final class SelectionStateMachineTests: XCTestCase {
    func testDragInAllFourDirections() {
        for end in [CGPoint(x: 40,y: 50), CGPoint(x: -40,y: 50), CGPoint(x: 40,y: -50), CGPoint(x: -40,y: -50)] {
            var state = SelectionStateMachine()
            XCTAssertNil(state.mouseDown(at: .zero))
            state.move(to: end)
            XCTAssertEqual(state.mouseUp(at: end), CGRect(x: min(0,end.x),y: min(0,end.y),width: 40,height: 50))
            XCTAssertEqual(state.phase, .finished)
        }
    }
    func testTwoClickSelectionAndPreview() {
        var state = SelectionStateMachine()
        _ = state.mouseDown(at: CGPoint(x: 10,y: 20))
        XCTAssertNil(state.mouseUp(at: CGPoint(x: 11,y: 21)))
        XCTAssertEqual(state.phase, .awaitingSecondClick)
        state.move(to: CGPoint(x: 50,y: 80))
        XCTAssertEqual(state.rectangle, CGRect(x: 10,y: 20,width: 40,height: 60))
        XCTAssertEqual(state.mouseDown(at: CGPoint(x: 50,y: 80)), state.rectangle)
        XCTAssertEqual(state.phase, .finished)
        XCTAssertNil(state.mouseUp(at: CGPoint(x: 50,y: 80)))
    }
    func testThresholdBoundary() {
        var below = SelectionStateMachine()
        _ = below.mouseDown(at: .zero)
        XCTAssertNil(below.mouseUp(at: CGPoint(x: 2,y: 3)))
        XCTAssertEqual(below.phase, .awaitingSecondClick)
        var exact = SelectionStateMachine()
        _ = exact.mouseDown(at: .zero)
        XCTAssertNotNil(exact.mouseUp(at: CGPoint(x: 2.4,y: 3.2)))
        XCTAssertEqual(exact.phase, .finished)
    }
    func testZeroAndTinySelectionReset() {
        for point in [CGPoint.zero, CGPoint(x: 1,y: 100), CGPoint(x: 100,y: 1)] {
            var state = SelectionStateMachine()
            _ = state.mouseDown(at: .zero); _ = state.mouseUp(at: .zero)
            XCTAssertNil(state.mouseDown(at: point))
            XCTAssertEqual(state.phase, .idle)
            XCTAssertNil(state.anchor)
        }
    }
    func testEscapeFromEveryUnfinishedPhase() {
        for phase in 0...2 {
            var state = SelectionStateMachine()
            if phase > 0 { _ = state.mouseDown(at: .zero) }
            if phase > 1 { _ = state.mouseUp(at: .zero) }
            state.cancel()
            XCTAssertEqual(state.phase, .cancelled)
            XCTAssertNil(state.rectangle)
            XCTAssertNil(state.mouseUp(at: CGPoint(x: 100,y: 100)))
        }
    }
    func testTravelThresholdRemembersDragExcursion() {
        var state = SelectionStateMachine()
        _ = state.mouseDown(at: .zero)
        state.move(to: CGPoint(x: 50,y: 50))
        XCTAssertNotNil(state.mouseUp(at: CGPoint(x: 2,y: 2)))
    }
}

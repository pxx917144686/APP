import XCTest
@testable import GRDB

class PoolTests: XCTestCase {
    
    private func makeCounterPool(maximumCount: Int) -> Pool<Int> {
        let countMutex = Mutex(0)
        return Pool(maximumCount: maximumCount, makeElement: { _ in
            countMutex.increment()
        })
    }
    
    func testElementsAreReused() throws {
        let pool = makeCounterPool(maximumCount: 2)
        
        
        let first = try pool.get()
        XCTAssertEqual(first.element, 1)
        first.release(.reuse)
        
        
        let second = try pool.get()
        XCTAssertEqual(second.element, 1)
        
        
        let third = try pool.get()
        XCTAssertEqual(third.element, 2)
        
        
        second.release(.reuse)
        third.release(.reuse)
        
        
        let fourth = try pool.get()
        XCTAssertEqual(fourth.element, 1)
        let fifth = try pool.get()
        XCTAssertEqual(fifth.element, 2)
        fourth.release(.reuse)
        fifth.release(.reuse)
    }
    
    func testElementsCanBeDiscarded() throws {
        let pool = makeCounterPool(maximumCount: 2)
        
        
        let first = try pool.get()
        XCTAssertEqual(first.element, 1)
        first.release(.reuse)
        
        
        let second = try pool.get()
        XCTAssertEqual(second.element, 1)
        
        
        let third = try pool.get()
        XCTAssertEqual(third.element, 2)
        
        
        second.release(.reuse)
        third.release(.discard)
        
        
        let fourth = try pool.get()
        XCTAssertEqual(fourth.element, 1)
        let fifth = try pool.get()
        XCTAssertEqual(fifth.element, 3)
        fourth.release(.reuse)
        fifth.release(.reuse)
    }
    
    func testRemoveAll() throws {
        let pool = makeCounterPool(maximumCount: 2)
        
        
        let first = try pool.get()
        XCTAssertEqual(first.element, 1)
        let second = try pool.get()
        XCTAssertEqual(second.element, 2)
        
        
        pool.removeAll()
        
        
        first.release(.reuse)
        second.release(.reuse)
        
        
        let third = try pool.get()
        XCTAssertEqual(third.element, 3)
        let fourth = try pool.get()
        XCTAssertEqual(fourth.element, 4)
        third.release(.reuse)
        fourth.release(.reuse)
    }
    
    func testBarrierLocksElements() throws {
        let expectation = self.expectation(description: "lock")
        expectation.isInverted = true
        
        let pool = makeCounterPool(maximumCount: 1)
        var element: Int?
        let s1 = DispatchSemaphore(value: 0)
        let s2 = DispatchSemaphore(value: 0)
        let s3 = DispatchSemaphore(value: 0)
        
        DispatchQueue.global().async {
            pool.barrier {
                s1.signal()
                s2.wait()
            }
        }
        
        DispatchQueue.global().async {
            
            s1.wait()
            
            let first = try! pool.get()
            element = first.element
            first.release(.reuse)
            expectation.fulfill()
            s3.signal()
        }
        
        
        waitForExpectations(timeout: 1)
        
        
        s2.signal()
        
        
        s3.wait()
        XCTAssertEqual(element, 1)
    }
    
    func testBarrierIsLockedByOneUsedElementOutOfOne() throws {
        let expectation = self.expectation(description: "lock")
        expectation.isInverted = true
        
        let pool = makeCounterPool(maximumCount: 1)
        
        
        let first = try pool.get()
        XCTAssertEqual(first.element, 1)
        
        let s = DispatchSemaphore(value: 0)
        DispatchQueue.global().async {
            pool.barrier { }
            expectation.fulfill()
            s.signal()
        }
        
        
        waitForExpectations(timeout: 1)
        
        
        first.release(.reuse)
        
        
        s.wait()
        
        
        let second = try pool.get()
        XCTAssertEqual(second.element, 1)
        second.release(.reuse)
    }
    
    func testBarrierIsLockedByOneUsedElementOutOfTwo() throws {
        let expectation = self.expectation(description: "lock")
        expectation.isInverted = true
        
        let pool = makeCounterPool(maximumCount: 2)
        
        
        let first = try pool.get()
        XCTAssertEqual(first.element, 1)
        let second = try pool.get()
        XCTAssertEqual(second.element, 2)
        
        
        first.release(.reuse)
        
        let s = DispatchSemaphore(value: 0)
        DispatchQueue.global().async {
            pool.barrier { }
            expectation.fulfill()
            s.signal()
        }
        
        
        waitForExpectations(timeout: 1)
        
        
        second.release(.reuse)
        
        
        s.wait()
        
        
        let third = try pool.get()
        XCTAssertEqual(third.element, 1)
        third.release(.reuse)
    }
    
    func testBarrierIsLockedByTwoUsedElementsOutOfTwo() throws {
        let expectation = self.expectation(description: "lock")
        expectation.isInverted = true
        
        let pool = makeCounterPool(maximumCount: 2)
        
        
        let first = try pool.get()
        XCTAssertEqual(first.element, 1)
        let second = try pool.get()
        XCTAssertEqual(second.element, 2)
        
        let s = DispatchSemaphore(value: 0)
        DispatchQueue.global().async {
            pool.barrier { }
            expectation.fulfill()
            s.signal()
        }
        
        
        waitForExpectations(timeout: 1)
        
        
        first.release(.reuse)
        second.release(.reuse)
        
        
        s.wait()
        
        
        let third = try pool.get()
        XCTAssertEqual(third.element, 1)
        third.release(.reuse)
    }

    func testBarrierRemoveAll() throws {
        let expectation = self.expectation(description: "lock")
        expectation.isInverted = true
        
        let pool = makeCounterPool(maximumCount: 1)
        
        
        let first = try pool.get()
        XCTAssertEqual(first.element, 1)
        
        let s = DispatchSemaphore(value: 0)
        DispatchQueue.global().async {
            
            pool.barrier { pool.removeAll() }
            expectation.fulfill()
            s.signal()
        }
        
        
        waitForExpectations(timeout: 1)
        
        
        first.release(.reuse)
        
        
        s.wait()
        
        
        let second = try pool.get()
        XCTAssertEqual(second.element, 2)
        second.release(.reuse)
    }
}

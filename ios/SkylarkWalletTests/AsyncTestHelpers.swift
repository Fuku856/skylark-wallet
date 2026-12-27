import XCTest

@MainActor
@discardableResult
func waitUntil(
    timeout: Duration = .seconds(5),
    pollInterval: Duration = .milliseconds(10),
    description: String = "condition",
    file: StaticString = #filePath,
    line: UInt = #line,
    _ condition: @MainActor () -> Bool
) async -> Bool {
    let clock = ContinuousClock()
    let deadline = clock.now.advanced(by: timeout)
    while !Task.isCancelled {
        if condition() {
            return true
        }
        if clock.now >= deadline {
            XCTFail(
                "Timed out after \(timeout) waiting for \(description)",
                file: file,
                line: line
            )
            return false
        }
        do {
            try await Task.sleep(for: pollInterval)
        } catch {
            XCTFail(
                "Cancelled while waiting for \(description)",
                file: file,
                line: line
            )
            return false
        }
    }
    XCTFail(
        "Cancelled while waiting for \(description)",
        file: file,
        line: line
    )
    return false
}

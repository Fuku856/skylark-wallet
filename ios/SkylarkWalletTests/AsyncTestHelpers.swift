import XCTest

@MainActor
@discardableResult
func waitUntil(
    timeoutMilliseconds: Int = 5_000,
    pollMilliseconds: Int = 10,
    description: String = "condition",
    file: StaticString = #filePath,
    line: UInt = #line,
    _ condition: @MainActor () -> Bool
) async -> Bool {
    let clock = ContinuousClock()
    let deadline = clock.now.advanced(by: .milliseconds(timeoutMilliseconds))
    while true {
        if condition() {
            return true
        }
        if clock.now >= deadline {
            XCTFail(
                "Timed out after \(timeoutMilliseconds)ms waiting for \(description)",
                file: file,
                line: line
            )
            return false
        }
        try? await Task.sleep(for: .milliseconds(pollMilliseconds))
    }
}

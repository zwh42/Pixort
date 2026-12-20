// From the repository root:
// swiftc -O -whole-module-optimization PhotoOrganize/Domain/*.swift scripts/benchmark_swipe.swift -o /tmp/pixort-swipe
// /tmp/pixort-swipe
//
// Local CPU measurements only. No PhotoKit access, image decoding, UI, or disk I/O.
import Foundation

@main
struct SwipeWindowBenchmark {
    @inline(never)
    static func separateScan(_ session: OrganizeSession) -> [String] {
        let progress = session.progressSnapshot()
        guard let current = progress.firstRemainingID else { return [] }
        return [current] + session.remainingIDs.dropFirst().prefix(3)
    }

    @inline(never)
    static func sharedScan(_ session: OrganizeSession) -> [String] {
        let progress = session.progressSnapshot()
        guard let current = progress.firstRemainingID else { return [] }
        return [current] + progress.upcomingIDs
    }

    static func medianMS<T: Equatable>(samples: Int = 101, expected: T, _ run: () -> T) -> String {
        var timings: [UInt64] = []
        for _ in 0..<samples {
            let start = DispatchTime.now().uptimeNanoseconds
            let result = run()
            timings.append(DispatchTime.now().uptimeNanoseconds - start)
            precondition(result == expected)
        }
        let median = Double(timings.sorted()[samples / 2]) / 1_000_000
        return String(format: "%.4f", median)
    }

    static func main() {
        let ids = (0..<20_000).map { "sample-\($0)" }
        var session = OrganizeSession(source: .demo, mode: .swipe, scope: PhotoScope(), photoIDs: ids)
        for seen in [0, 10_000, 19_000] {
            session.decisions = Dictionary(uniqueKeysWithValues: ids.prefix(seen).map { ($0, .keep) })
            let expected = Array(ids.dropFirst(seen).prefix(4))
            let separate = medianMS(expected: expected) { separateScan(session) }
            let shared = medianMS(expected: expected) { sharedScan(session) }
            print("seen=\(seen) separate_ms=\(separate) shared_ms=\(shared)")
        }
    }
}

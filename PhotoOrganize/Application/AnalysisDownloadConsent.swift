import Foundation
import Observation

/// One answer covers all concurrent resource requests for the current scan.
/// Stopping a scan releases waiters without recording a new user preference.
@MainActor @Observable
final class AnalysisDownloadConsent {
    private(set) var isPrompting = false
    @ObservationIgnored private(set) var choice: Bool?
    @ObservationIgnored private(set) var usedNetwork = false
    @ObservationIgnored private var waiters = [CheckedContinuation<Bool, Never>]()

    func begin(preservingChoice: Bool) {
        cancel()
        if !preservingChoice { choice = nil }
        usedNetwork = false
    }

    func request(on network: PhotoAnalysisNetwork, inBackground: Bool) async -> Bool {
        guard !Task.isCancelled, network.isOnline else { return false }
        if network.downloadsWithoutConsent {
            usedNetwork = true
            return true
        }
        guard !inBackground else { return false }
        if let choice {
            if choice { usedNetwork = true }
            return choice
        }
        return await withCheckedContinuation { continuation in
            waiters.append(continuation)
            isPrompting = true
        }
    }

    func respond(allow: Bool, on network: PhotoAnalysisNetwork) {
        guard isPrompting else { return }
        let permitted = allow && network.isOnline
        choice = permitted
        if permitted { usedNetwork = true }
        finish(allow: permitted)
    }

    func cancel() { finish(allow: false) }

    private func finish(allow: Bool) {
        guard !waiters.isEmpty else { return }
        isPrompting = false
        let pending = waiters
        waiters.removeAll()
        for waiter in pending { waiter.resume(returning: allow) }
    }
}

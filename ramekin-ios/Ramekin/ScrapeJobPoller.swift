import Foundation

/// How a followed scrape job ended.
enum ScrapeJobPollResult {
    case completed(ScrapeJobResponse)
    case failed(ScrapeJobResponse)
}

/// Follows imports and proposals until the server says the job has stopped.
/// A recipe can be ready to open while its steps are still running.
struct ScrapeJobPoller {
    var getScrape: (UUID) async throws -> ScrapeJobResponse
    var intervalNanoseconds: UInt64
    /// Polls that may fail in a row (a dropped connection, a server restart)
    /// before giving up.
    var maxConsecutiveErrors = 3

    /// Passes every poll to `onUpdate`, including the terminal one. The
    /// server fails a step that runs past its deadline. Throws
    /// `CancellationError` when the task is cancelled, or the last error once
    /// `maxConsecutiveErrors` polls in a row fail.
    @MainActor
    func poll(
        _ jobId: UUID,
        onUpdate: (ScrapeJobResponse) -> Void = { _ in }
    ) async throws -> ScrapeJobPollResult {
        var consecutiveErrors = 0
        while true {
            try Task.checkCancellation()
            let job: ScrapeJobResponse
            do {
                job = try await getScrape(jobId)
                consecutiveErrors = 0
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                consecutiveErrors += 1
                if consecutiveErrors >= maxConsecutiveErrors {
                    throw error
                }
                try await Task.sleep(nanoseconds: intervalNanoseconds)
                continue
            }
            try Task.checkCancellation()
            onUpdate(job)
            if job.isTerminal {
                return job.status == .completed ? .completed(job) : .failed(job)
            }
            try await Task.sleep(nanoseconds: intervalNanoseconds)
        }
    }
}

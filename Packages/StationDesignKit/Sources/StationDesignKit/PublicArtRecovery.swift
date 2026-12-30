import CoreGraphics
import Foundation
import Network

/// Keeps asking for art that failed to load for as long as its view stays on screen.
///
/// A failure that can pass (offline, a timeout, a busy server) is retried a few times with growing gaps. After that the
/// view waits for a reason to expect better: the network changed, the app came forward, or the player refreshed.
/// Art the server refused, or that isn't an image, is final.
public final class PublicArtRecovery {
    public static let shared: PublicArtRecovery = {
        let recovery = PublicArtRecovery(cache: .shared)
        Task { await recovery.watch(NWPathMonitor().map(\.status)) }
        return recovery
    }()

    private let cache: PublicImageCache
    private let backoff: [Duration]
    private var generation = 0
    private var waiting: [UUID: AsyncStream<Void>.Continuation] = [:]

    init(cache: PublicImageCache, backoff: [Duration] = [.seconds(2), .seconds(4), .seconds(8), .seconds(16)]) {
        self.cache = cache
        self.backoff = backoff
    }

    /// Asks again at once for everything still missing on screen.
    public func retryNow() {
        generation += 1
        for waiter in waiting.values { waiter.finish() }
    }

    /// Runs `fetch`, a read of `url` through the image cache, until it returns art. Nil once the failure is final or the
    /// calling task is cancelled. `onFailure` runs after every failed try, so the view can show its placeholder meanwhile.
    public func load(_ url: URL, fetch: () async -> CGImage?, onFailure: () -> Void) async -> CGImage? {
        var delays = backoff[...]
        while true {
            let asked = generation
            let image = await fetch()
            guard !Task.isCancelled else { return nil }
            if let image { return image }
            onFailure()
            guard let hold = await cache.retryHold(for: url) else { return nil }
            await wait(since: asked, atMost: delays.popFirst().map { max($0, hold) })
            guard !Task.isCancelled else { return nil }
            if generation != asked { delays = backoff[...] }
        }
    }

    /// The first status only says where the network stands. Each later one that can carry traffic is worth another try.
    func watch(_ statuses: some AsyncSequence<NWPath.Status, Never>) async {
        for await status in statuses.dropFirst() where status == .satisfied { retryNow() }
    }

    /// Returns at the first `retryNow` since `asked`, after `delay`, or when the calling task is cancelled.
    private func wait(since asked: Int, atMost delay: Duration?) async {
        guard generation == asked else { return }
        let (wake, waiter) = AsyncStream.makeStream(of: Void.self)
        let id = UUID()
        waiting[id] = waiter
        let timer = delay.map { delay in
            Task {
                try await Task.sleep(for: delay)
                waiter.finish()
            }
        }
        for await _ in wake {}
        timer?.cancel()
        waiting[id] = nil
    }
}

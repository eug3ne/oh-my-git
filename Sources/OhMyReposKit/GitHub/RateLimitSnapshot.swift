import Foundation

/// Quota observed from GitHub's `X-RateLimit-*` response headers.
/// Adapted from RepoBar's RateLimitSnapshot (MIT license).
public struct RateLimitSnapshot: Codable, Sendable {
    let resource: String?
    let limit: Int?
    let remaining: Int?
    let used: Int?
    let reset: Date?
    let fetchedAt: Date

    static func from(response: HTTPURLResponse, now: Date = Date()) -> RateLimitSnapshot? {
        let limit = Int(response.value(forHTTPHeaderField: "X-RateLimit-Limit") ?? "")
        let remaining = Int(response.value(forHTTPHeaderField: "X-RateLimit-Remaining") ?? "")
        let used = Int(response.value(forHTTPHeaderField: "X-RateLimit-Used") ?? "")
        let resource = response.value(forHTTPHeaderField: "X-RateLimit-Resource")
        let reset = response.value(forHTTPHeaderField: "X-RateLimit-Reset")
            .flatMap(TimeInterval.init)
            .map { Date(timeIntervalSince1970: $0) }

        if limit == nil, remaining == nil, reset == nil, used == nil, resource == nil {
            return nil // No headers present; avoid producing empty snapshots.
        }

        return RateLimitSnapshot(
            resource: resource,
            limit: limit,
            remaining: remaining,
            used: used,
            reset: reset,
            fetchedAt: now
        )
    }
}

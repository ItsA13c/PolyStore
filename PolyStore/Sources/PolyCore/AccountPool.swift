import Foundation

public struct RefreshFailure: Equatable {
    public let name: String
    public let reason: String
    public init(name: String, reason: String) {
        self.name = name
        self.reason = reason
    }
}

public struct RefreshOutcome: Equatable {
    public var refreshedBundleIDs: [String]
    public var failed: [RefreshFailure]
    public var expiredAccountIDs: [String]
    public var cancelled: Bool

    public var summaryLine: String {
        if cancelled {
            return "Cancelled after \(refreshedBundleIDs.count) app(s)."
        }
        var parts: [String] = []
        if !refreshedBundleIDs.isEmpty {
            parts.append("\(refreshedBundleIDs.count) app\(refreshedBundleIDs.count == 1 ? "" : "s") refreshed")
        }
        if !failed.isEmpty {
            let names = failed.map { "\($0.name) (\($0.reason))" }.joined(separator: ", ")
            parts.append("Not refreshed: \(names)")
        }
        return parts.isEmpty ? "No apps to refresh." : parts.joined(separator: ". ") + "."
    }
}

public enum AccountPoolError: Error, LocalizedError {
    case sessionEnded(String)
    case allFull
    case notSignedIn

    public var errorDescription: String? {
        switch self {
        case .sessionEnded(let msg): return msg.isEmpty ? "Session expired. Sign in again." : msg
        case .allFull: return "All signed-in Apple IDs are out of App IDs. Add another Apple ID or wait for one to expire."
        case .notSignedIn: return "Not signed in."
        }
    }
}

/// Pure, deterministic multi-Apple-ID pooling, failover, and isolated refresh engine.
public enum AccountPool {
    /// Returns the account responsible for refreshing `app` (preserving original Team ID affinity).
    public static func accountID(for app: InstalledApp, accounts: [AppleAccount], fallbackID: String) -> String {
        if let match = accounts.first(where: { $0.teamID == app.team }) {
            return match.id
        }
        return fallbackID
    }

    /// Aggregates unified pool quota statistics across all signed-in accounts.
    public static func summary(accounts: [AppleAccount], installed: [InstalledApp], auto: Bool) -> PoolSummary {
        var totalUsed = 0
        var totalMax = 0
        var totalLeft = 0
        var freeAccounts = 0
        var unchecked = 0
        var needsAuth = 0
        var unlimited = false
        var nextExpiries: [Date] = []

        for acct in accounts {
            if !acct.isSessionOK { needsAuth += 1 }
            if acct.isFreeEffective {
                freeAccounts += 1
                if let q = acct.quota, let used = q.used {
                    totalUsed += used
                    totalMax += q.max
                    totalLeft += max(q.max - used, 0)
                    if let exp = q.nextExpiry { nextExpiries.append(exp) }
                } else {
                    unchecked += 1
                    totalMax += AccountQuota.defaultFreeMax
                }
            } else {
                unlimited = true
            }
        }

        let managedApps = installed.filter { $0.certSerial.isEmpty }.count
        return PoolSummary(
            auto: auto,
            accountCount: accounts.count,
            freeAccounts: freeAccounts,
            unlimited: unlimited,
            totalUsed: totalUsed,
            totalMax: totalMax,
            totalLeft: totalLeft,
            unchecked: unchecked,
            needsAuth: needsAuth,
            totalApps: managedApps,
            nextExpiry: nextExpiries.min()
        )
    }

    /// Selects the optimal signed-in Apple ID for a new install.
    ///
    /// Rules:
    /// 1. Skip accounts flagged `sessionOK == false` unless every account is expired.
    /// 2. Keep `preferred` if healthy and has headroom (paid, unchecked, or `left >= needed`).
    /// 3. Otherwise prefer: paid team → free team with highest remaining slots (tie-break: soonest reset) → unchecked.
    /// 4. Returns `nil` when every candidate is excluded or known to be full.
    public static func pickBest(
        needed: Int = 1,
        preferred: String = "",
        excluding: Set<String> = [],
        accounts: [AppleAccount]
    ) -> AppleAccount? {
        let candidates = accounts.filter { !excluding.contains($0.id) }
        guard !candidates.isEmpty else { return nil }

        let healthy = candidates.filter { $0.isSessionOK }
        let pool = healthy.isEmpty ? candidates : healthy

        if let pref = pool.first(where: { $0.id == preferred }) {
            let left = pref.quota?.left
            if pref.isSessionOK && (!pref.isFreeEffective || left == nil || left! >= needed) {
                return pref
            }
        }

        if let paid = pool.first(where: { !$0.isFreeEffective }) {
            return paid
        }

        var withRoom: [(left: Int, reset: Date, account: AppleAccount)] = []
        var unchecked: [AppleAccount] = []
        for acct in pool {
            if let left = acct.quota?.left {
                if left >= needed {
                    withRoom.append((left, acct.quota?.nextExpiry ?? .distantFuture, acct))
                }
            } else {
                unchecked.append(acct)
            }
        }

        if let best = withRoom.sorted(by: {
            if $0.left != $1.left { return $0.left > $1.left }
            return $0.reset < $1.reset
        }).first {
            return best.account
        }

        return unchecked.first
    }

    /// Refreshes apps grouped by their original Team ID / account while isolating `sessionEnded` failures
    /// so expired accounts never block refreshing healthy accounts.
    public static func refreshAllIsolated(
        accounts: inout [AppleAccount],
        apps: [InstalledApp],
        activeAccountID: String,
        perform: (AppleAccount, [InstalledApp]) async throws -> [String]
    ) async -> RefreshOutcome {
        let appleApps = apps.filter { $0.certSerial.isEmpty }
        guard !appleApps.isEmpty else {
            return RefreshOutcome(refreshedBundleIDs: [], failed: [], expiredAccountIDs: [], cancelled: false)
        }

        var groups: [String: [InstalledApp]] = [:]
        var groupOrder: [String] = []
        for app in appleApps {
            let id = accountID(for: app, accounts: accounts, fallbackID: activeAccountID)
            if groups[id] == nil { groupOrder.append(id) }
            groups[id, default: []].append(app)
        }

        var refreshed: [String] = []
        var failed: [RefreshFailure] = []
        var expired: [String] = []

        for acctID in groupOrder {
            let group = groups[acctID] ?? []
            guard let idx = accounts.firstIndex(where: { $0.id == acctID }) else {
                failed.append(contentsOf: group.map { RefreshFailure(name: $0.name, reason: "Account missing") })
                continue
            }
            do {
                let done = try await perform(accounts[idx], group)
                refreshed.append(contentsOf: done)
                var q = accounts[idx].quota ?? AccountQuota(free: accounts[idx].isFree)
                q.sessionOK = true
                q.lastError = ""
                accounts[idx].quota = q
            } catch AccountPoolError.sessionEnded(let msg) {
                var q = accounts[idx].quota ?? AccountQuota(free: accounts[idx].isFree)
                q.sessionOK = false
                q.lastError = msg
                accounts[idx].quota = q
                expired.append(acctID)
                failed.append(contentsOf: group.map { RefreshFailure(name: $0.name, reason: msg.isEmpty ? "Needs sign-in" : msg) })
            } catch is CancellationError {
                return RefreshOutcome(refreshedBundleIDs: refreshed, failed: failed, expiredAccountIDs: expired, cancelled: true)
            } catch {
                failed.append(contentsOf: group.map { RefreshFailure(name: $0.name, reason: error.localizedDescription) })
            }
        }

        return RefreshOutcome(refreshedBundleIDs: refreshed, failed: failed, expiredAccountIDs: expired, cancelled: false)
    }
}

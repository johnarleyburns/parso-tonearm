import Foundation
import TonearmWatchProtocol

// MARK: - Seams

/// The result of resolving a desired watch track into a phone-local file ready to transfer.
public enum PhoneWatchAudioResolution: Sendable, Equatable {
    /// A complete local file exists (imported asset or a fully-populated cache entry).
    case cached(URL, bytes: Int64, sha256: String?)
    /// The track's container/codec is not watch-playable — a permanent skip.
    case unsupported(reason: String)
    /// No local asset and the remote source could not be reached right now.
    case unavailable
    /// Local bytes were found, but preparing the watch's AAC copy failed.
    case preparationFailed
    /// The source needs re-authentication before it can be fetched.
    case needsAuth
}

/// A watch-compatible derivative that is ready to hand to the file-transfer channel. The URL is
/// phone-local and never crosses the protocol; only the opaque content hash and the bytes do.
public struct PhoneWatchArtworkTransfer: Sendable, Equatable {
    public let fileURL: URL
    public let artworkID: String
    public let role: WatchArtworkRole
    public let expectedBytes: Int64
    public let sha256: String

    public init(fileURL: URL, artworkID: String, role: WatchArtworkRole,
                expectedBytes: Int64, sha256: String) {
        self.fileURL = fileURL
        self.artworkID = artworkID
        self.role = role
        self.expectedBytes = expectedBytes
        self.sha256 = sha256
    }
}

/// The derivative-backed bindings and bytes prepared for one desired track. A cover and custom
/// asset are deliberately independent so the cover remains a fallback while custom art arrives.
public struct PhoneWatchArtworkResolution: Sendable, Equatable {
    public let coverArtworkID: String?
    public let customArtworkID: String?
    public let transfers: [PhoneWatchArtworkTransfer]

    public init(coverArtworkID: String? = nil, customArtworkID: String? = nil,
                transfers: [PhoneWatchArtworkTransfer] = []) {
        self.coverArtworkID = coverArtworkID
        self.customArtworkID = customArtworkID
        self.transfers = transfers
    }
}

/// Shared projection cache between the transfer manager and the request handler. It contains only
/// derivative IDs, never source artwork identifiers or file URLs.
public actor PhoneWatchArtworkBindingRegistry {
    private var bindings: [String: (cover: String?, custom: String?)] = [:]

    public init() {}

    public func set(trackID: String, coverArtworkID: String?, customArtworkID: String?) {
        bindings[trackID] = (coverArtworkID, customArtworkID)
    }

    public func binding(for trackID: String) -> (coverArtworkID: String?, customArtworkID: String?) {
        let binding = bindings[trackID]
        return (binding?.cover, binding?.custom)
    }
}

/// Resolves the real selected phone cover/custom art at watch-transfer time. Implementations may
/// persist a derivative-backed custom binding while preparing the resolution.
public protocol PhoneWatchArtworkResolving: Sendable {
    func resolveArtwork(trackID: WatchTrackID) async -> PhoneWatchArtworkResolution?
}

/// Sibling to the audio transfer seam. Keeping artwork separate lets the manager gate it without
/// making older test transports or mixed-version peers understand a new operation.
public protocol PhoneWatchArtworkTransferring: Sendable {
    func transferArtwork(_ transfer: PhoneWatchArtworkTransfer) async throws
}

/// Resolves watch track IDs into transferable phone-local files (§8.1 "resolve remote audio into
/// the existing phone cache before transfer"). The real implementation lives in `Sources/App/Watch`;
/// tests inject a deterministic fake.
public protocol PhoneWatchAudioResolving: Sendable {
    func resolve(trackID: WatchTrackID) async -> PhoneWatchAudioResolution
    /// A cheap, side-effect-free classification for the planner — does not perform the fetch.
    func transferability(trackID: WatchTrackID) async -> PhoneWatchTransferability
}

/// Hands a file to WatchConnectivity (or a fake writer). §8.2: sender-side progress is phone UI
/// only; the watch reports installation truth separately.
public protocol PhoneWatchFileTransferring: Sendable {
    /// Throws on rejection. A thrown `WatchProtocolFault` carries the code the scheduler classifies;
    /// any other error is treated as transient.
    func transfer(fileURL: URL, trackID: WatchTrackID, expectedBytes: Int64, sha256: String?) async throws
    /// Track IDs the framework still lists as outstanding at launch/activation (§8.2 rehydrate).
    func outstandingTransfers() async -> [WatchTrackID]
    /// Best-effort cancellation; must be idempotent if delivery wins the race.
    func cancelTransfer(trackID: WatchTrackID) async
}

/// The phone's current network policy for watch transfers. Returns false when the only available
/// path is cellular and cellular downloading is disabled → the UI shows `Waiting for Wi-Fi`.
public protocol PhoneWatchNetworkGate: Sendable {
    func canTransferNow() async -> Bool
}

/// A gate that always permits transfers — the default when no policy is injected.
public struct PhoneWatchAlwaysOnNetworkGate: PhoneWatchNetworkGate {
    public init() {}
    public func canTransferNow() async -> Bool { true }
}

// MARK: - Manager

/// The phone transfer manager (§8.2). Owns the reconcile → schedule → transfer loop, persisting
/// every state transition through `PhoneWatchDownloadStore` before touching the transfer seam so a
/// crash is always recoverable. Unwired until Phase 6 constructs it from `AppState`.
public actor PhoneWatchDownloadManager {
    private let store: PhoneWatchDownloadStore
    private let resolver: any PhoneWatchAudioResolving
    private let transfer: any PhoneWatchFileTransferring
    private let networkGate: any PhoneWatchNetworkGate
    private let emitRoots: @Sendable ([WatchDownloadRootDescriptor], Int64) async -> Void
    private let rootExpander: @Sendable (PhoneWatchDownloadRoot) async -> [String]
    private let keepsPlaylistsLive: Bool
    private let now: @Sendable () -> Date
    private let artworkResolver: (any PhoneWatchArtworkResolving)?
    private let artworkTransfer: (any PhoneWatchArtworkTransferring)?
    private let artworkCapability: @Sendable () async -> Bool
    private let publishArtworkBindings: @Sendable (String, String?, String?) async -> Void

    private var explicitRetryTrackIDs: Set<String> = []
    /// trackID → last observed fraction and when it last changed (stall detection).
    private var transferProgress: [String: (fraction: Double, at: Date)] = [:]
    private var desiredArtworkTrackIDs: Set<String> = []
    private var artworkPlans: [String: PhoneWatchArtworkResolution] = [:]
    private var artworkSentIDs: Set<String> = []
    private var isPumping = false
    private var retryWakeTask: Task<Void, Never>?

    /// Allow time for the watch's install acknowledgement after WCSession finishes.
    public static let installationAcknowledgementTimeout: TimeInterval = 24 * 60 * 60

    public init(store: PhoneWatchDownloadStore,
                resolver: any PhoneWatchAudioResolving,
                transfer: any PhoneWatchFileTransferring,
                networkGate: any PhoneWatchNetworkGate = PhoneWatchAlwaysOnNetworkGate(),
                emitRoots: @escaping @Sendable ([WatchDownloadRootDescriptor], Int64) async -> Void = { _, _ in },
                rootExpander: @escaping @Sendable (PhoneWatchDownloadRoot) async -> [String] = { $0.desiredTrackIDs },
                keepsPlaylistsLive: Bool = true,
                now: @escaping @Sendable () -> Date = { Date() },
                artworkResolver: (any PhoneWatchArtworkResolving)? = nil,
                artworkTransfer: (any PhoneWatchArtworkTransferring)? = nil,
                artworkCapability: @escaping @Sendable () async -> Bool = { true },
                publishArtworkBindings: @escaping @Sendable (String, String?, String?) async -> Void = { _, _, _ in }) {
        self.store = store
        self.resolver = resolver
        self.transfer = transfer
        self.networkGate = networkGate
        self.emitRoots = emitRoots
        self.rootExpander = rootExpander
        self.keepsPlaylistsLive = keepsPlaylistsLive
        self.now = now
        self.artworkResolver = artworkResolver
        self.artworkTransfer = artworkTransfer
        self.artworkCapability = artworkCapability
        self.publishArtworkBindings = publishArtworkBindings
    }

    // MARK: - Root mutations

    /// Replace the complete desired-root set (§5.3 `setDownloadRoots` is never a delta).
    public func setRoots(_ roots: [PhoneWatchDownloadRoot]) async throws {
        try await store.replaceRoots(roots)
        try await reconcile()
        try await emitCurrentRoots()
    }

    /// Re-run the desired-root reconciliation after a phone-side custom-art assignment. The
    /// binding and derivative are prepared lazily here, so no watch UI or Now Playing surface is
    /// required to schedule the bytes.
    public func artworkDidChange() async throws {
        try await reconcile()
        try await emitCurrentRoots()
    }

    public func addRoot(_ root: PhoneWatchDownloadRoot) async throws {
        try await store.upsertRoot(root)
        try await reconcile()
        try await emitCurrentRoots()
    }

    public func removeRoot(rootID: String) async throws {
        try await store.deleteRoot(rootID: rootID)
        try await reconcile()
        try await emitCurrentRoots()
    }

    /// Remove a track from every selected collection, not just its single-track root.
    /// Frozen selections ensure a later playlist refresh cannot silently add it back.
    public func removeTracks(_ trackIDs: Set<String>) async throws {
        var roots = try await store.roots()
        for index in roots.indices { roots[index].desiredTrackIDs.removeAll { trackIDs.contains($0) } }
        try await store.replaceRoots(roots.filter { !$0.desiredTrackIDs.isEmpty })
        for var job in try await store.jobs() where trackIDs.contains(job.trackID) {
            await transfer.cancelTransfer(trackID: WatchTrackID(job.trackID))
            job.state = .cancelled
            job.updatedAt = now()
            try await store.upsertJob(job)
            explicitRetryTrackIDs.remove(job.trackID)
        }
        try await reconcile()
        try await emitCurrentRoots()
    }

    /// A retry the user explicitly asked for — one attempt, higher priority (§8.1 bucket 2).
    public func requestRetry(trackID: String) async throws {
        if Set(await transfer.outstandingTransfers().map(\.rawValue)).contains(trackID) {
            // WatchConnectivity still owns the transfer; only a detected stall may be replaced.
            guard let progress = transferProgress[trackID],
                  PhoneWatchTransferScheduler.isStalled(lastProgressAt: progress.at, now: now()) else { return }
            await transfer.cancelTransfer(trackID: WatchTrackID(trackID))
            transferProgress[trackID] = nil
            for var job in try await store.jobs() where job.trackID == trackID
                && (job.state == .transferring || job.state == .sent) {
                job.state = .cancelled
                job.updatedAt = now()
                try await store.upsertJob(job)
            }
        }
        explicitRetryTrackIDs.insert(trackID)
        try await reconcile()
    }

    /// Retry a specific job by request ID (Phase 8 P3 "Try Again"). Resolves the job's track and
    /// funnels through the same explicit-retry path, which revives a failed *or* cancelled job.
    public func requestRetry(requestID: String) async throws {
        guard var job = try await store.jobs().first(where: { $0.requestID == requestID }) else { return }
        if job.state == .sent || job.state == .failed || job.state == .transferring {
            guard !(try await store.installedTrackIDs()).contains(job.trackID) else { return }
            // An explicit restart is different from automatic reconciliation: cancel the
            // old system-owned transfer before scheduling one replacement, never two copies.
            job.state = .cancelled
            job.updatedAt = now()
            try await store.upsertJob(job)
            await transfer.cancelTransfer(trackID: WatchTrackID(job.trackID))
        }
        explicitRetryTrackIDs.insert(job.trackID)
        try await reconcile()
    }

    /// Phase 8 (P3/P4): pause a desired root from the iPhone. The root stays declared to the watch
    /// (installed tracks are kept), but reconcile stops feeding its tracks to the transfer loop and
    /// cancels any in-flight job that no other unpaused root still wants.
    public func pauseRoot(rootID: String) async throws {
        try await setRootPaused(rootID: rootID, paused: true)
    }

    /// Resume a paused root; reconcile re-queues whatever is still missing.
    public func resumeRoot(rootID: String) async throws {
        try await setRootPaused(rootID: rootID, paused: false)
    }

    private func setRootPaused(rootID: String, paused: Bool) async throws {
        guard var root = try await store.roots().first(where: { $0.rootID == rootID }),
              root.paused != paused else { return }
        root.paused = paused
        try await store.upsertRoot(root)
        if !paused {
            let wanted = Set(root.desiredTrackIDs)
            for job in try await store.jobs() where job.state == .cancelled && wanted.contains(job.trackID) {
                explicitRetryTrackIDs.insert(job.trackID)
            }
        }
        try await reconcile()
    }

    /// Phase 8 (P3): cancel one job. A user-cancelled job stays cancelled until an explicit retry
    /// (the planner change in this phase enforces that); a best-effort transfer cancel is issued in
    /// case delivery has not already won the race.
    public func cancelJob(requestID: String) async throws {
        let installed = try await store.installedTrackIDs()
        guard var job = try await store.jobs().first(where: { $0.requestID == requestID }),
              !installed.contains(job.trackID), job.state != .cancelled else { return }
        job.state = .cancelled
        job.updatedAt = now()
        try await store.upsertJob(job)
        await transfer.cancelTransfer(trackID: WatchTrackID(job.trackID))
        transferProgress[job.trackID] = nil
        try await reconcile()
    }

    /// Records fresh fractions and returns the outstanding tracks whose fraction has not moved
    /// for the stall threshold.
    public func stalledTrackIDs(transferFractions: [String: Double]) async -> Set<String> {
        let outstanding = Set(await transfer.outstandingTransfers().map(\.rawValue))
        let current = now()
        for track in transferProgress.keys where !outstanding.contains(track) { transferProgress[track] = nil }
        var stalled: Set<String> = []
        for track in outstanding {
            let fraction = transferFractions[track] ?? 0
            if let known = transferProgress[track], known.fraction == fraction {
                if fraction < 1, PhoneWatchTransferScheduler.isStalled(lastProgressAt: known.at, now: current) {
                    stalled.insert(track)
                }
            } else {
                transferProgress[track] = (fraction, current)
            }
        }
        return stalled
    }

    private func emitCurrentRoots() async throws {
        let revision = try await store.bumpRevision()
        let descriptors = try await store.roots().map(\.descriptor)
        await emitRoots(descriptors, revision)
    }

    // MARK: - Manifest ingest

    /// Apply the watch's latest manifest (§1.6 second authority) and re-reconcile. Per-track bytes
    /// are not in the payload, so a known job's `expectedBytes` fills in where available.
    public func ingestManifest(_ payload: WatchManifestPayload, reconcileDownloads: Bool = true) async throws {
        let previouslyInstalled = try await store.installedTrackIDs()
        // The watch owns installed truth. Missing prior assets require user approval,
        // not an automatic resend. Apple-owned transfers remain independently tracked.
        artworkSentIDs.formIntersection(Set(payload.installedArtworkIDs.map { $0.lowercased() }))
        let existing = try await store.jobs()
        let jobsByTrack = Dictionary(existing.map { ($0.trackID, $0) },
                                     uniquingKeysWith: { a, b in a.updatedAt >= b.updatedAt ? a : b })
        let entries = payload.readyTrackIDs.map { id -> PhoneWatchManifestEntry in
            PhoneWatchManifestEntry(trackID: id.rawValue,
                                    bytes: jobsByTrack[id.rawValue]?.expectedBytes ?? 0,
                                    manifestID: payload.manifestID,
                                    reportedAt: payload.generatedAt)
        }
        try await store.replaceManifest(entries)
        let roots = try await store.roots()
        let desired = Set(roots.flatMap(\.desiredTrackIDs))
        // Jobs already failed before this manifest (e.g. retry-exhausted); tracks that this
        // manifest newly reports lost still wait for the user's approval.
        let alreadyFailed = Set(existing.filter { $0.state == .failed }.map(\.trackID))
        let lost = previouslyInstalled.subtracting(payload.readyTrackIDs.map(\.rawValue)).intersection(desired)
        for id in lost {
            var job = jobsByTrack[id] ?? PhoneWatchDownloadJob(trackID: id,
                rootIDs: roots.filter { $0.desiredTrackIDs.contains(id) }.map(\.rootID))
            try await failFromError(&job, code: .transferFailed)
        }
        // A watch that reports nothing installed while roots still desire tracks has lost its
        // catalog (e.g. store rebuilt after an upgrade). Retry-exhausted transfers were tuned for
        // transient network failures, not this, so revive retryable failures without requiring
        // the user's Try Again.
        if payload.readyTrackIDs.isEmpty, !desired.isEmpty {
            for job in try await store.jobs()
            where job.state == .failed && alreadyFailed.contains(job.trackID)
                && desired.contains(job.trackID) && (job.failureClass?.isRetryable ?? true) {
                explicitRetryTrackIDs.insert(job.trackID)
            }
        }
        if reconcileDownloads { try await reconcile() }
    }

    /// Periodic reconciliation also resumes persisted transient retries whose backoff elapsed.
    public func tick() async throws {
        try await reconcile()
    }

    /// WCSession reports delivery errors asynchronously, after enqueue has returned.
    public func transferFailed(trackID: WatchTrackID, code: WatchProtocolErrorCode) async throws {
        let installed = try await store.installedTrackIDs()
        guard !installed.contains(trackID.rawValue),
              var job = try await store.jobs().first(where: { $0.trackID == trackID.rawValue }),
              job.state == .sent || job.state == .transferring else { return }
        try await failFromError(&job, code: code, retryTransientFailures: true)
        await armRetryWake()
    }

    /// Sender completion is not installation. It starts the watch acknowledgement grace
    /// period; the file may have spent many minutes in the system's transfer queue first.
    public func transferDelivered(trackID: WatchTrackID) async throws {
        guard !(try await store.installedTrackIDs()).contains(trackID.rawValue),
              var job = try await store.jobs().first(where: { $0.trackID == trackID.rawValue }),
              job.state == .sent || job.state == .transferring else { return }
        job.deliveryCompletedAt = now()
        try await store.upsertJob(job)
    }

    // MARK: - Reconcile + pump

    /// Recompute the plan from persisted roots, jobs, and the watch manifest, apply it durably,
    /// then dispatch as many transfers as the caps allow.
    public func reconcile() async throws {
        let storedRoots = try await store.roots()
        // Playlist roots stay live: re-expand them; track/album batches are frozen snapshots.
        var roots: [PhoneWatchDownloadRoot] = []
        for root in storedRoots {
            if root.kind == .playlist && keepsPlaylistsLive {
                var live = root
                live.desiredTrackIDs = await rootExpander(root)
                roots.append(live)
            } else {
                roots.append(root)
            }
        }

        // Phase 8: paused roots stay declared to the watch (installed tracks are kept) but are
        // excluded from planning, so their in-flight jobs are cancelled and nothing new is queued.
        let activeRoots = roots.filter { !$0.paused }
        desiredArtworkTrackIDs = Set(activeRoots.flatMap(\.desiredTrackIDs))

        artworkPlans = [:]
        if await artworkCapability(), await networkGate.canTransferNow(),
           let artworkResolver {
            for trackID in desiredArtworkTrackIDs.sorted() {
                let resolved = await artworkResolver.resolveArtwork(trackID: WatchTrackID(trackID))
                if let resolved {
                    artworkPlans[trackID] = resolved
                    await publishArtworkBindings(trackID, resolved.coverArtworkID, resolved.customArtworkID)
                } else {
                    // The phone's authoritative custom-art binding may have been cleared since
                    // the previous reconcile. Remove the cached projection so a later collection
                    // response cannot resurrect a stale derivative ID on the watch.
                    await publishArtworkBindings(trackID, nil, nil)
                }
            }
        }

        let installed = try await store.installedTrackIDs()
        let outstanding = Set(await transfer.outstandingTransfers().map(\.rawValue))
        // A queued file is not installed truth. Recover lost deliveries and watch-side
        // rejections, while leaving transfers still owned by WCSession alone.
        for var job in try await store.jobs() where job.state == .sent && !installed.contains(job.trackID) {
            if now().timeIntervalSince(job.updatedAt) >= Self.installationAcknowledgementTimeout {
                try await failFromError(&job, code: .transferFailed)
                continue
            }
            if outstanding.contains(job.trackID) {
                if job.deliveryCompletedAt != nil {
                    job.deliveryCompletedAt = nil
                    try await store.upsertJob(job)
                }
            } else if let completed = job.deliveryCompletedAt {
                if now().timeIntervalSince(completed) >= Self.installationAcknowledgementTimeout {
                    try await failFromError(&job, code: .transferFailed)
                }
            } else {
                // Covers a missed completion callback or an app relaunch. The first
                // observation of delivery finishing starts the persisted grace period.
                job.deliveryCompletedAt = now()
                try await store.upsertJob(job)
            }
        }
        let existing = try await store.jobs()

        var transferability: [String: PhoneWatchTransferability] = [:]
        for track in Set(activeRoots.flatMap(\.desiredTrackIDs)) where !installed.contains(track) {
            transferability[track] = await resolver.transferability(trackID: WatchTrackID(track))
        }

        let ts = now()
        // Only user-approved retries enter the planner's reset set.
        let retrySet = explicitRetryTrackIDs

        let plan = PhoneWatchDownloadPlanner.plan(
            roots: activeRoots, installedTrackIDs: installed, existingJobs: existing,
            transferability: { transferability[$0] ?? .unavailable },
            explicitRetryTrackIDs: retrySet, outstandingTrackIDs: outstanding)

        let jobsByTrack = Dictionary(existing.map { ($0.trackID, $0) },
                                     uniquingKeysWith: { a, b in a.updatedAt >= b.updatedAt ? a : b })
        let jobsByRequest = Dictionary(uniqueKeysWithValues: existing.map { ($0.requestID, $0) })
        var writes: [PhoneWatchDownloadJob] = []

        for planned in plan.toCreate where jobsByTrack[planned.trackID]?.isActive != true {
            writes.append(PhoneWatchDownloadJob(
                trackID: planned.trackID, rootIDs: planned.rootIDs, priority: planned.priority,
                state: .queued, expectedBytes: planned.expectedBytes,
                expectedSHA256: planned.expectedSHA256, createdAt: ts, updatedAt: ts))
        }
        for requestID in plan.toReset {
            guard var job = jobsByRequest[requestID] else { continue }
            job.state = .queued
            job.failureClass = nil
            job.errorCode = nil
            job.message = nil
            job.nextAttemptAt = nil
            job.updatedAt = ts
            writes.append(job)
        }
        var cancelledTracks: [String] = []
        for requestID in plan.toCancel {
            guard var job = jobsByRequest[requestID] else { continue }
            job.state = .cancelled
            job.updatedAt = ts
            writes.append(job)
            cancelledTracks.append(job.trackID)
        }
        if !writes.isEmpty { try await store.upsertJobs(writes) }
        for track in cancelledTracks {
            await transfer.cancelTransfer(trackID: WatchTrackID(track))
        }

        explicitRetryTrackIDs.subtract(plan.toReset.compactMap { jobsByRequest[$0]?.trackID })
        explicitRetryTrackIDs.subtract(plan.toCreate.map(\.trackID))
        explicitRetryTrackIDs.subtract(installed)

        // Paused roots keep their settled jobs (a `.sent`-but-unconfirmed job is the dedup guard),
        // so the prune "desired" set spans *all* roots, not just the active ones.
        try await store.pruneSettledJobs(installedTrackIDs: installed,
                                         desiredTrackIDs: Set(roots.flatMap(\.desiredTrackIDs)))

        try await pump()
    }

    /// Dispatch transfers until the in-flight caps or the network gate stop us. Failed jobs with a
    /// future `nextAttemptAt` are naturally excluded, so this terminates.
    public func pump() async throws {
        guard !isPumping else { return }
        isPumping = true
        defer { isPumping = false }
        var canNetwork = false
        while true {
            let jobs = try await store.jobs()
            canNetwork = await networkGate.canTransferNow()

            if !canNetwork {
                let waiting = jobs.filter {
                    $0.state == .queued && ($0.nextAttemptAt ?? .distantPast) <= now()
                }
                if !waiting.isEmpty {
                    try await store.upsertJobs(waiting.map {
                        var j = $0; j.state = .waitingForWiFi; j.updatedAt = now(); return j
                    })
                }
                return
            }

            let resume = jobs.filter { $0.state == .waitingForWiFi }
            if !resume.isEmpty {
                try await store.upsertJobs(resume.map {
                    var j = $0; j.state = .queued; j.updatedAt = now(); return j
                })
                continue
            }

            let next = PhoneWatchTransferScheduler.nextDispatch(
                jobs: jobs, now: now(), canTransferOnNetwork: canNetwork,
                outstandingTrackIDs: Set(await transfer.outstandingTransfers().map(\.rawValue)))
            guard let requestID = next.first,
                  var job = jobs.first(where: { $0.requestID == requestID }) else { break }

            job.state = .resolving
            job.updatedAt = now()
            try await store.upsertJob(job)

            let resolution = await resolver.resolve(trackID: WatchTrackID(job.trackID))
            guard let resolving = try await store.jobs().first(where: { $0.requestID == requestID }),
                  resolving.state == .resolving else { continue }
            switch resolution {
            case .unsupported(let reason):
                try await fail(&job, class: .fileUnsupported, code: .unsupportedAudio, message: reason)
            case .unavailable:
                try await fail(&job, class: .sourceUnavailable, code: .sourceUnavailable,
                               message: WatchProtocolErrorCode.sourceUnavailable.safeDisplayMessage)
            case .preparationFailed:
                try await fail(&job, class: .sourceUnavailable, code: .transferFailed,
                               message: String(localized: "iPhone could not convert the local audio to watch AAC. No audio file was submitted."))
            case .needsAuth:
                try await fail(&job, class: .needsAuth, code: .authenticationRequired,
                               message: WatchProtocolErrorCode.authenticationRequired.safeDisplayMessage)
            case .cached(let url, let bytes, let sha):
                job.state = .transferring
                job.deliveryCompletedAt = nil
                job.expectedBytes = bytes
                job.expectedSHA256 = sha ?? job.expectedSHA256
                job.updatedAt = now()
                try await store.upsertJob(job)
                do {
                    try await transfer.transfer(fileURL: url, trackID: WatchTrackID(job.trackID),
                                                expectedBytes: bytes, sha256: sha)
                    // Delegate errors or cancellation can arrive while the actor is suspended
                    // in the transfer seam. Do not overwrite that newer durable state.
                    guard let latest = try await store.jobs().first(where: { $0.requestID == requestID }),
                          latest.state == .transferring else { continue }
                    job.state = .sent
                    job.deliveryCompletedAt = latest.deliveryCompletedAt
                    job.failureClass = nil
                    job.errorCode = nil
                    job.message = nil
                    job.updatedAt = now()
                    try await store.upsertJob(job)
                } catch let fault as WatchProtocolFault {
                    try await failFromError(&job, code: fault.code, retryTransientFailures: true)
                } catch {
                    try await failFromError(&job, code: .transferFailed, retryTransientFailures: true)
                }
            }
        }
        guard canNetwork else { return }
        await pumpArtwork()
        await armRetryWake()
    }

    /// Artwork is dispatched after the audio queue has had its turn. It has no independent job
    /// row because content-addressed IDs plus the watch manifest are the durable dedup truth.
    private func pumpArtwork() async {
        guard await artworkCapability(), let artworkTransfer else { return }
        for trackID in desiredArtworkTrackIDs.sorted() {
            guard let plan = artworkPlans[trackID] else { continue }
            for asset in plan.transfers {
                let normalizedID = asset.artworkID.lowercased()
                guard !artworkSentIDs.contains(normalizedID) else { continue }
                do {
                    try await artworkTransfer.transferArtwork(asset)
                    artworkSentIDs.insert(normalizedID)
                } catch {
                    // The next manifest/reconcile retries a missing asset. A failed artwork
                    // delivery must not poison the independent audio job.
                }
                try? FileManager.default.removeItem(at: asset.fileURL)
            }
        }
    }

    /// Re-attach to Apple-owned transfers after relaunch. Interrupted work absent
    /// from the system queue asks for approval rather than silently re-enqueueing.
    public func resumeOutstanding() async throws {
        let outstanding = Set(await transfer.outstandingTransfers().map(\.rawValue))
        let jobs = try await store.jobs()
        let stranded = jobs.filter {
            ($0.state == .transferring || $0.state == .resolving) && !outstanding.contains($0.trackID)
        }
        for var job in stranded { try await failFromError(&job, code: .transferFailed) }
        try await reconcile()
    }

    // MARK: - Status

    public func statusSnapshot(transferFractions: [String: Double] = [:]) async throws -> WatchDownloadStatusSnapshot {
        let jobs = try await store.jobs()
        let installed = try await store.installedTrackIDs()
        let roots = try await store.roots()
        let outstanding = Set(await transfer.outstandingTransfers().map(\.rawValue))
        let desired = Set(roots.flatMap(\.desiredTrackIDs))
        let paused = Set(roots.filter(\.paused).map(\.rootID))
        let stalled = await stalledTrackIDs(transferFractions: transferFractions)
        let activities = jobs.filter { desired.contains($0.trackID) && !installed.contains($0.trackID)
            && $0.state != .cancelled }.map { job -> WatchDownloadActivity in
            let stage: WatchDownloadActivity.Stage
            let fraction = transferFractions[job.trackID]
            if !job.rootIDs.isEmpty && job.rootIDs.allSatisfy({ paused.contains($0) }) {
                stage = .paused
            } else {
                switch job.state {
                case .queued: stage = .queued
                case .transferring where stalled.contains(job.trackID): stage = .stalled
                case .resolving, .transferring: stage = .preparing
                case .waitingForWiFi: stage = .waitingForWiFi
                case .failed: stage = .failed
                case .sent:
                    if stalled.contains(job.trackID) { stage = .stalled }
                    else if let fraction, fraction > 0 && fraction < 1 { stage = .transferring }
                    else if outstanding.contains(job.trackID) && (fraction ?? 0) < 1 { stage = .waitingForDelivery }
                    else { stage = .awaitingInstallation }
                case .cancelled: stage = .paused
                }
            }
            let title = roots.first { $0.kind == .track && $0.desiredTrackIDs.contains(job.trackID) }?.title ?? ""
            return WatchDownloadActivity(trackID: WatchTrackID(job.trackID), title: title, stage: stage,
                fractionComplete: fraction, message: job.message)
        }
        return WatchDownloadStatusSnapshot(
            revision: try await store.currentRevision(),
            queuedCount: jobs.filter { $0.state == .queued || $0.state == .resolving }.count,
            activeCount: activities.filter { $0.stage == .transferring }.count,
            waitingForWiFiCount: jobs.filter { $0.state == .waitingForWiFi }.count,
            failedCount: jobs.filter { $0.state == .failed }.count,
            readyCount: installed.count,
            roots: Self.rootStatuses(roots: roots, jobs: jobs, installed: installed),
            activities: activities, generatedAt: now())
    }

    /// Watch redesign D1 — each root's progress and the specific reason it is waiting. Pure, so the
    /// precedence (complete > paused > downloading > Wi-Fi > queued > failed) is host-tested.
    public static func rootStatuses(roots: [PhoneWatchDownloadRoot], jobs: [PhoneWatchDownloadJob],
                                    installed: Set<String>) -> [WatchDownloadRootStatus] {
        let jobsByTrack = Dictionary(grouping: jobs, by: \.trackID)
        return roots.map { root in
            let desired = root.desiredTrackIDs
            let ready = desired.filter { installed.contains($0) }.count
            let states = desired.flatMap { jobsByTrack[$0] ?? [] }.map(\.state)
            let failed = states.filter { $0 == .failed }.count
            let state: WatchDownloadRootStatus.State
            if !desired.isEmpty && ready >= desired.count {
                state = .complete
            } else if root.paused {
                state = .paused
            } else if states.contains(.transferring) || states.contains(.resolving) {
                state = .downloading
            } else if states.contains(.waitingForWiFi) {
                state = .waitingForWiFi
            } else if states.contains(.queued) {
                state = .queued
            } else if failed > 0 {
                state = .failed
            } else {
                state = .queued
            }
            return WatchDownloadRootStatus(
                rootID: root.rootID, title: root.title, desiredCount: desired.count,
                readyCount: ready, failedCount: failed, state: state, trackIDs: desired.map(WatchTrackID.init))
        }
    }

    /// Watch redesign D1 — apply a control sent from the watch's "On This Watch" screen. A `nil`
    /// root addresses every root. Stop removes the root (and so its tracks) from the watch.
    public func applyControl(_ control: WatchDownloadControl) async throws {
        let roots = try await store.roots()
        let targets = control.rootID.map { id in roots.filter { $0.rootID == id } } ?? roots
        switch control.action {
        case .pause:
            for root in targets { try await setRootPaused(rootID: root.rootID, paused: true) }
        case .resume:
            for root in targets { try await setRootPaused(rootID: root.rootID, paused: false) }
        case .stop:
            for root in targets { try await store.deleteRoot(rootID: root.rootID) }
            try await reconcile()
            try await emitCurrentRoots()
        case .retryFailed:
            let wanted = Set(targets.flatMap(\.desiredTrackIDs))
            for job in try await store.jobs() where job.state == .failed && wanted.contains(job.trackID) {
                try await requestRetry(requestID: job.requestID)
            }
            try await reconcile()
        }
    }

    /// Bytes still to transfer for desired-but-not-installed tracks.
    public func estimatedRemainingBytes() async throws -> Int64 {
        let installed = try await store.installedTrackIDs()
        return try await store.jobs()
            .filter { $0.state != .sent && $0.state != .cancelled && !installed.contains($0.trackID) }
            .reduce(0) { $0 + ($1.expectedBytes ?? 0) }
    }

    // MARK: - Failure helpers

    private func fail(_ job: inout PhoneWatchDownloadJob, class cls: PhoneWatchFailureClass,
                      code: WatchProtocolErrorCode, message: String,
                      retryTransientFailures: Bool = false) async throws {
        job.failureClass = cls
        job.errorCode = code.rawValue
        job.attempt += 1
        if retryTransientFailures, cls.isRetryable,
           job.attempt < PhoneWatchTransferScheduler.maxAutomaticAttempts {
            let delay = PhoneWatchTransferScheduler.backoff(attempt: job.attempt)
            job.state = .queued
            job.nextAttemptAt = now().addingTimeInterval(delay)
            job.message = "\(message) Retrying automatically."
        } else {
            job.state = .failed
            job.nextAttemptAt = nil
            job.message = cls.isRetryable ? "\(message) Retry this transfer?" : message
        }
        job.updatedAt = now()
        try await store.upsertJob(job)
    }

    private func failFromError(_ job: inout PhoneWatchDownloadJob, code: WatchProtocolErrorCode,
                               retryTransientFailures: Bool = false) async throws {
        try await fail(&job, class: PhoneWatchTransferScheduler.classify(code),
                       code: code, message: code.safeDisplayMessage,
                       retryTransientFailures: retryTransientFailures)
    }

    /// A lifecycle tick is not guaranteed to land when the backoff ends. Keep one wakeup for the
    /// earliest persisted retry; a later lifecycle or manifest tick remains a safe fallback.
    private func armRetryWake() async {
        let next = (try? await store.jobs())?
            .compactMap(\.nextAttemptAt)
            .filter { $0 > now() }
            .min()
        retryWakeTask?.cancel()
        guard let next else { retryWakeTask = nil; return }
        let delay = max(0, next.timeIntervalSince(now()))
        retryWakeTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            guard !Task.isCancelled else { return }
            try? await self?.tick()
        }
    }
}

import XCTest
import Combine
@testable import AgentSessions

/// SPEC §10.7 + K16. Two obligations:
///
/// 1. **Completeness** — the catalog builds a correctly typed runtime for every `SessionSource`,
///    so a new source that forgets its adapter fails here rather than crashing at
///    the first `catalog[.newSource]`.
/// 2. **Silence (K16)** — the catalog publishes nothing that changes after init. Every
///    catalog consumer would otherwise re-render on every index tick, which is strictly
///    worse than the twelve-`@StateObject` wiring it replaces.
///
/// `@MainActor` throughout: the catalog's init is main-actor isolated, and forcing the
/// registry's descriptors materializes `static let`s that touch AppKit.
@MainActor
final class SessionProviderCatalogTests: XCTestCase {

    // MARK: - Completeness

    func testCatalogCoversEverySourceWithRuntimes() {
        let catalog = SessionProviderCatalog()
        XCTAssertEqual(Set(catalog.runtimes.keys), Set(SessionSource.allCases))
        for s in SessionSource.allCases {
            XCTAssertEqual(catalog[s].source, s)
            _ = catalog[s].searchAdapter
        }
    }

    /// The runtime's indexer is the concrete class that source's adapter names, and the
    /// typed downcast helper agrees with the type-erased `indexerObject`.
    func testTypedIndexerLookupMatchesRuntimeObject() {
        let catalog = SessionProviderCatalog()
        assertIndexer(catalog, source: .codex, is: SessionIndexer.self)
        assertIndexer(catalog, source: .claude, is: ClaudeSessionIndexer.self)
        assertIndexer(catalog, source: .antigravity, is: AntigravitySessionIndexer.self)
        assertIndexer(catalog, source: .opencode, is: OpenCodeSessionIndexer.self)
        assertIndexer(catalog, source: .hermes, is: HermesSessionIndexer.self)
        assertIndexer(catalog, source: .copilot, is: CopilotSessionIndexer.self)
        assertIndexer(catalog, source: .droid, is: DroidSessionIndexer.self)
        assertIndexer(catalog, source: .openclaw, is: OpenClawSessionIndexer.self)
        assertIndexer(catalog, source: .cursor, is: CursorSessionIndexer.self)
        assertIndexer(catalog, source: .pi, is: PiSessionIndexer.self)
        assertIndexer(catalog, source: .kimi, is: KimiSessionIndexer.self)
        assertIndexer(catalog, source: .grok, is: GrokSessionIndexer.self)
        assertIndexer(catalog, source: .qwen, is: QwenSessionIndexer.self)
        assertIndexer(catalog, source: .devin, is: DevinSessionIndexer.self)
        assertIndexer(catalog, source: .fx, is: FxSessionIndexer.self)
        assertIndexer(catalog, source: .cline, is: ClineSessionIndexer.self)
        assertIndexer(catalog, source: .deepseekHarness, is: DeepSeekHarnessSessionIndexer.self)
    }

    /// Registry order must mirror `SessionSource.allCases` order (SPEC §10.1) — the catalog
    /// builds indexers in that order, so it is also the construction order that replaced
    /// `AgentSessionsApp`'s twelve `@StateObject` declarations.
    func testRegistryOrderMatchesAllCasesOrder() {
        XCTAssertEqual(SessionSourceRegistry.ordered.map { $0.descriptor.source },
                       SessionSource.allCases)
    }

    /// Every registered adapter produces a runtime whose `source` matches the descriptor it
    /// was declared under. Concrete indexer-class pairing is checked independently above.
    func testEveryAdapterRuntimeReportsItsOwnSource() {
        let catalog = SessionProviderCatalog()
        for adapter in SessionSourceRegistry.ordered {
            let source = adapter.descriptor.source
            XCTAssertEqual(catalog[source].source, source)
        }
    }

    func testRuntimeIdentitySnapshotCapabilityMatchesDescriptor() {
        let catalog = SessionProviderCatalog()
        for adapter in SessionSourceRegistry.ordered {
            let source = adapter.descriptor.source
            let descriptorUsesIdentity = adapter.descriptor.parseFullByIdentity != nil
                && adapter.descriptor.searchUsesIdentityAtURL != nil
            XCTAssertEqual(catalog[source].handle.searchIdentitySnapshots.isApplicable,
                           descriptorUsesIdentity,
                           "\(source)")
        }
    }

    private func assertIndexer<T: ObservableObject>(_ catalog: SessionProviderCatalog,
                                                     source: SessionSource,
                                                     is type: T.Type,
                                                     file: StaticString = #filePath,
                                                     line: UInt = #line) {
        guard let erased = catalog[source].indexerObject as? T else {
            return XCTFail("Runtime for \(source) is not \(T.self)", file: file, line: line)
        }
        XCTAssertTrue(catalog.indexer(source, as: type) === erased, file: file, line: line)
    }

    // MARK: - K16: the catalog publishes nothing

    /// Structural check: no `@Published` stored properties at all.
    func testCatalogHasNoPublishedStoredProperties() {
        let catalog = SessionProviderCatalog()
        let published = Mirror(reflecting: catalog).children.filter {
            String(describing: type(of: $0.value)).contains("Published")
        }
        XCTAssertTrue(published.isEmpty,
                      "catalog must publish nothing post-init; found \(published.map { $0.label ?? "?" })")
    }

    /// Behavioural check: churning a source's indexer — the exact traffic a real index run
    /// produces — must not make the catalog emit `objectWillChange`.
    ///
    /// The published properties are driven directly rather than via `handle.refresh(…)`:
    /// a real refresh would scan the developer's own session directories, and every
    /// provider `refresh` early-returns unless that agent is enabled, so it would prove
    /// nothing in most environments. Setting the properties fires each indexer's
    /// `objectWillChange` unconditionally, which is what this test needs to stay silent
    /// at the catalog.
    func testCatalogDoesNotEmitWhenAnIndexerChurns() {
        let catalog = SessionProviderCatalog()
        var emissions = 0
        let token = catalog.objectWillChange.sink { _ in emissions += 1 }
        defer { token.cancel() }

        let codex = catalog.indexer(.codex, as: SessionIndexer.self)
        codex.isIndexing = true
        codex.filesProcessed = 7
        codex.totalFiles = 12
        codex.launchPhase = .scanning
        codex.isIndexing = false
        codex.launchPhase = .ready

        let grok = catalog.indexer(.grok, as: GrokSessionIndexer.self)
        grok.isProcessingTranscripts = true
        grok.indexingError = "synthetic"
        grok.launchPhase = .ready

        XCTAssertEqual(emissions, 0, "catalog emitted objectWillChange on indexer churn")
    }

    /// The handles must observe the same objects the catalog retains: a value pushed into a
    /// concrete indexer shows up through the type-erased handle, with no downcast.
    func testHandleReadsTrackTheRetainedIndexer() {
        let catalog = SessionProviderCatalog()
        let grok = catalog.indexer(.grok, as: GrokSessionIndexer.self)
        grok.launchPhase = .scanning
        XCTAssertEqual(catalog[.grok].handle.currentLaunchPhase(), .scanning)
        grok.isIndexing = true
        XCTAssertTrue(catalog[.grok].handle.currentIsIndexing())
        grok.launchPhase = .ready
        XCTAssertEqual(catalog[.grok].handle.currentLaunchPhase(), .ready)
    }

    /// `UnifiedSessionIndexer.performProviderRefresh` triggers a provider refresh and then
    /// polls `currentIsIndexing()` to learn when that refresh finished, because only then is
    /// the provider's session list current enough to hand to search ingest. The poll starts
    /// immediately after `refresh(...)` returns, so the contract every indexer owes it is:
    /// **`isIndexing` must be observable as `true` by the time `refresh` returns.**
    ///
    /// Claude was the one provider that broke it — it published the flag from inside
    /// `publishAfterCurrentUpdate` (a main-queue hop plus two `Task.yield()`s), so the first
    /// poll read `false`, the wait loop exited after zero iterations, and the kick ran
    /// against the *pre-refresh* session list: empty at launch, and byte-identical across the
    /// monitor path's before/after fingerprint comparison, which then suppressed the kick
    /// outright. Claude's search corpus stopped advancing entirely.
    func testRefreshPublishesIsIndexingBeforeItReturns() {
        withSandboxedClaudeEnvironment { sandbox in

        // Optional, and explicitly dropped in the defer below — which runs before the defaults
        // restore in the harness. Restoring the sessions-root override is a real value change,
        // and ClaudeSessionIndexer's own FilteredDefaultsObserver (:158) answers a change by
        // scheduling another refresh — one that would run against the developer's real root,
        // after the IndexDB hook is already back. Releasing the indexer here leaves nothing to
        // answer it, instead of depending on this local going out of scope at the right moment.
        var indexer: ClaudeSessionIndexer? = sandboxedClaudeIndexer(sandbox)
        defer {
            indexer?.cancelInFlightWork()
            indexer = nil
        }

        XCTAssertEqual(indexer?.isIndexing, false, "precondition: a freshly built indexer is idle")
        indexer?.refresh(mode: .incremental, trigger: .launch, executionProfile: .interactive)
        XCTAssertEqual(indexer?.isIndexing, true,
                       "refresh() must publish isIndexing synchronously; performProviderRefresh polls it the instant refresh returns")

        // The other half of the contract. `shouldRefreshSource` is
        // `isAgentEnabled(source) && !currentIsIndexing()`, so a flag that never clears drops
        // every later refresh at that guard — the same stall from the opposite direction, and
        // just as silent. Waiting for the real transition (rather than only asserting the
        // leading edge) also guarantees the sandbox outlives the refresh's own DB work.
        //
        // Known cost: this wait is what makes the test seconds rather than milliseconds —
        // measured 3.7s / 8.6s / 5.6s / 5.1s across four runs, against ~0.013s before it was
        // added. Against an empty sandbox DB `hydrateFromIndexDBIfAvailable` always returns
        // nil, so the refresh always takes the 250ms retry sleep before scanning and
        // prewarming; the spread on top of that is scan/prewarm contention with whatever else
        // the machine is doing. That is the price of the teardown barrier the IndexDB sandbox
        // depends on, not stray waste — budget it deliberately before trimming it.
        let cleared = expectation(description: "claude refresh clears isIndexing")
        // The claim is "isIndexing cleared", not "cleared exactly once". `@Published` emits on
        // assignment rather than on change, so any future early-exit that assigns false a
        // second time would otherwise fail this test as an XCTest over-fulfil API violation —
        // pointing the next reader at the test instead of at the path they just added.
        cleared.assertForOverFulfill = false
        let watch = indexer?.$isIndexing.dropFirst().sink { if !$0 { cleared.fulfill() } }
        defer { watch?.cancel() }
        wait(for: [cleared], timeout: 30)
        XCTAssertEqual(indexer?.isIndexing, false,
                       "refresh() must clear isIndexing when it completes, or shouldRefreshSource drops every later refresh")

        // Pin the isolation itself, not just the behaviour it protects. Nothing above would
        // notice if the IndexDB hook stopped being honoured — the assertions never observe
        // the database — so the test would quietly go back to driving the developer's real
        // index and still report green, which is how its first version shipped. `IndexDB`
        // writes `<appSupport>/AgentSessions/index.db`, so this file existing under the
        // sandbox is proof the refresh above hydrated from there and nowhere else.
        XCTAssertTrue(
            FileManager.default.fileExists(
                atPath: sandbox.appendingPathComponent("AgentSessions/index.db").path),
            "the refresh must have hydrated from the sandboxed IndexDB, not the real one")

        }
    }

    /// The probe-cleanup notification sink is the one caller that reaches main-actor
    /// `refresh()` from a Combine closure carrying no isolation of its own, and it had no
    /// coverage at all — it was only ever exercised by a real probe cleanup. It reaches the
    /// main actor through `Task { @MainActor in }` rather than an `assumeIsolated` assertion
    /// precisely because its main-threadedness rests on two conventions nothing type-checks:
    /// `.receive(on: DispatchQueue.main)` on the pipeline, and ClaudeProbeProject posting from
    /// the main thread. Posting from a background queue here exercises the hop directly, so a
    /// future change that drops either convention shows up as a failure rather than as a trap
    /// in someone's cleanup run.
    func testProbeCleanupNotificationRefreshesTheSessionList() {
        withSandboxedClaudeEnvironment { sandbox in

        var indexer: ClaudeSessionIndexer? = sandboxedClaudeIndexer(sandbox)
        defer {
            indexer?.cancelInFlightWork()
            indexer = nil
        }

        let started = expectation(description: "probe cleanup triggers a refresh")
        started.assertForOverFulfill = false
        let watch = indexer?.$isIndexing.dropFirst().sink { if $0 { started.fulfill() } }
        defer { watch?.cancel() }

        XCTAssertEqual(indexer?.isIndexing, false, "precondition: a freshly built indexer is idle")
        DispatchQueue.global(qos: .utility).async {
            NotificationCenter.default.post(
                name: ClaudeProbeProject.didRunCleanupNotification,
                object: nil,
                userInfo: ["status": "success"])
        }

        wait(for: [started], timeout: 30)
        XCTAssertEqual(indexer?.isIndexing, true,
                       "a successful probe cleanup must refresh the session list so deleted probe sessions disappear")

        }
    }

    /// Claude enabled, its sessions root pointed at an empty temp directory, and `IndexDB`
    /// redirected into that same sandbox — then all three restored.
    ///
    /// `IndexDB()` opens the real ~/Library/Application Support/AgentSessions/index.db and is
    /// NOT scoped by the sessions-root override (that override only bounds filesystem
    /// discovery), so without the hook these tests would read — and via `upsertSessionMetaCore`
    /// write — the developer's live index. Anything `body` creates is released when it returns,
    /// which is before the restore below: that ordering matters, because putting the real
    /// sessions root back is a value change that ClaudeSessionIndexer's own defaults observer
    /// answers with another refresh.
    private func withSandboxedClaudeEnvironment(_ body: (URL) -> Void) {
        let defaults = UserDefaults.standard
        let overrideKey = PreferencesKey.Paths.claudeSessionsRootOverride
        // Derived, not spelled: `AgentEnablement.isEnabled` reads `descriptor.enablementKey`,
        // and a hand-written literal that drifts from it would write a dead key while
        // `defaultEnabled: .always` kept the test green — passing without controlling its
        // own precondition.
        let enabledKey = AgentEnablement.enablementKey(for: .claude)
        let previousOverride = defaults.string(forKey: overrideKey)
        let previousEnabled = defaults.object(forKey: enabledKey)

        let sandbox = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("claude-sandbox-\(UUID().uuidString)")
        let emptyRoot = sandbox.appendingPathComponent("sessions")
        try? FileManager.default.createDirectory(at: emptyRoot, withIntermediateDirectories: true)
        let previousProvider = IndexDBTestHooks.applicationSupportDirectoryProvider
        IndexDBTestHooks.applicationSupportDirectoryProvider = { sandbox }
        defaults.set(emptyRoot.path, forKey: overrideKey)
        defaults.set(true, forKey: enabledKey)
        defer {
            IndexDBTestHooks.applicationSupportDirectoryProvider = previousProvider
            if let previousOverride { defaults.set(previousOverride, forKey: overrideKey) }
            else { defaults.removeObject(forKey: overrideKey) }
            if let previousEnabled { defaults.set(previousEnabled, forKey: enabledKey) }
            else { defaults.removeObject(forKey: enabledKey) }
            // The indexers' IndexDBs can outlive `body`; deleting their open database
            // makes SQLite invalidate its file handles.
            IndexDBTestHooks.removeWhenDatabasesClose(sandbox)
        }

        body(sandbox)
    }

    /// An indexer that reads only the sandbox. The sessions-root override covers Claude Code,
    /// but discovery also reads Claude Desktop's local-agent-mode-sessions under the home
    /// folder, so on a Mac with Claude Desktop chats the refresh parsed every one of them:
    /// 46 chats took 25 to 30 s and timed out the 30 s wait. A home folder inside the
    /// sandbox keeps that lookup but finds nothing.
    private func sandboxedClaudeIndexer(_ sandbox: URL) -> ClaudeSessionIndexer {
        ClaudeSessionIndexer(discovery: ClaudeSessionDiscovery(
            customRoot: sandbox.appendingPathComponent("sessions").path,
            homeDirectory: sandbox))
    }

    /// `combineLatestArray` is the fold the pyramids collapse into (SPEC §3.4): it holds the
    /// latest of every upstream, emits nothing until all of them have produced, and keeps
    /// the input order.
    func testCombineLatestArrayHoldsLatestOfEachInOrder() {
        let a = CurrentValueSubject<Int, Never>(1)
        let b = PassthroughSubject<Int, Never>()
        var received: [[Int]] = []
        let token = Publishers.combineLatestArray([a.eraseToAnyPublisher(), b.eraseToAnyPublisher()])
            .sink { received.append($0) }
        defer { token.cancel() }

        XCTAssertTrue(received.isEmpty, "must not emit before every upstream has a value")
        b.send(2)
        XCTAssertEqual(received, [[1, 2]])
        a.send(3)
        XCTAssertEqual(received, [[1, 2], [3, 2]])
    }

    func testCombineLatestArrayEmitsEmptyForNoPublishers() {
        var received: [[Int]] = []
        let token = Publishers.combineLatestArray([AnyPublisher<Int, Never>]())
            .sink { received.append($0) }
        defer { token.cancel() }
        XCTAssertEqual(received, [[]])
    }

    // MARK: - SPEC §10.4 / §8.1: the launch-phase pipeline covers every source

    func testAudienceReadinessWaitsForEveryBlockingSource() {
        let state = LaunchState(
            sourcePhases: [.codex: .scanning, .claude: .ready],
            overallPhase: .ready,
            blockingSources: [.codex],
            hasDisplayedSessions: true
        )

        XCTAssertFalse(state.isAudienceReady)
        let finished = LaunchState(
            sourcePhases: [.codex: .ready, .claude: .ready],
            overallPhase: .ready,
            blockingSources: [],
            hasDisplayedSessions: true
        )
        XCTAssertTrue(finished.isAudienceReady)
        XCTAssertTrue(finished.isInitialSessionsSettled)

        let pendingPipeline = LaunchState(
            sourcePhases: [.codex: .ready, .claude: .ready],
            overallPhase: .ready,
            blockingSources: [],
            hasDisplayedSessions: true,
            hasPendingSessionUpdates: true
        )
        XCTAssertTrue(pendingPipeline.isAudienceReady)
        XCTAssertFalse(pendingPipeline.isInitialSessionsSettled)
    }

    func testInitialSessionsSettledWaitsForSlowerProviderSessionsToReachUnifiedList() throws {
        let codexPhase = CurrentValueSubject<LaunchPhase, Never>(.scanning)
        let codexSessions = CurrentValueSubject<[Session], Never>([])
        let claudePhase = CurrentValueSubject<LaunchPhase, Never>(.scanning)
        let claudeSessions = CurrentValueSubject<[Session], Never>([])

        var handles = FakeProviderHandles.allReady()
        handles[.codex] = FakeProviderHandles.handle(allSessions: codexSessions, launchPhase: codexPhase)
        handles[.claude] = FakeProviderHandles.handle(allSessions: claudeSessions, launchPhase: claudePhase)

        let suiteName = "InitialSessionsSettled-\(UUID().uuidString)"
        let scratch = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { scratch.removePersistentDomain(forName: suiteName) }
        for source in SessionSource.allCases {
            scratch.set(source == .codex || source == .claude, forKey: AgentEnablement.enablementKey(for: source))
        }

        let unified = UnifiedSessionIndexer(handles: handles)
        let savedIncludeCodex = unified.includeCodex
        let savedIncludeClaude = unified.includeClaude
        defer {
            unified.includeCodex = savedIncludeCodex
            unified.includeClaude = savedIncludeClaude
        }
        unified.includeCodex = true
        unified.includeClaude = true
        unified.syncAgentEnablementFromDefaults(defaults: scratch)
        drain(seconds: 0.3)

        let olderClaude = Session(
            id: "claude-older",
            source: .claude,
            startTime: Date(timeIntervalSince1970: 1_700_000_000),
            endTime: Date(timeIntervalSince1970: 1_700_000_100),
            model: "claude-sonnet-4",
            filePath: "/tmp/claude-older.jsonl",
            eventCount: 5,
            events: []
        )
        let newerCodex = Session(
            id: "codex-newer",
            source: .codex,
            startTime: Date(timeIntervalSince1970: 1_700_500_000),
            endTime: Date(timeIntervalSince1970: 1_700_500_100),
            model: "gpt-5",
            filePath: "/tmp/codex-newer.jsonl",
            eventCount: 5,
            events: []
        )

        // Fast provider finishes first with an older conversation while Codex is still scanning.
        claudeSessions.send([olderClaude])
        claudePhase.send(.ready)
        XCTAssertTrue(waitForCondition(timeout: 3) { unified.sessions.first?.id == olderClaude.id })
        XCTAssertFalse(unified.launchState.isInitialSessionsSettled,
                       "launch must not settle while Codex is still scanning")

        // Observe every launchState emission: the moment `isInitialSessionsSettled` first
        // flips true, `unified.sessions.first` must already be the slower provider's newer session.
        var firstSessionIDWhenSettled: String?
        let token = unified.$launchState.sink { state in
            if state.isInitialSessionsSettled, firstSessionIDWhenSettled == nil {
                firstSessionIDWhenSettled = unified.sessions.first?.id
            }
        }
        defer { token.cancel() }

        // Slower provider publishes its newer session and marks ready in the same MainActor turn.
        codexSessions.send([newerCodex])
        codexPhase.send(.ready)

        XCTAssertTrue(waitForCondition(timeout: 3) { firstSessionIDWhenSettled != nil },
                      "launchState never reached isInitialSessionsSettled")
        XCTAssertEqual(firstSessionIDWhenSettled, newerCodex.id,
                       "initial launch settled before Codex's newer session reached unified.sessions")
    }

    /// THE §8.1 proof. Before Task 7 the `launchPhase` pyramid combined ten of the twelve
    /// providers — `kimi` and `grok` were never added to it — so a phase change from either
    /// one could not move `launchState`. The unified indexer is built here over twelve fake
    /// handles (no real indexers, no disk), `kimi`'s phase subject is pushed, and the
    /// resulting `launchState.sourcePhases[.kimi]` must follow.
    ///
    /// It has to be the launch-phase pipeline that recomputes: the `include*` side-channel
    /// also calls `updateLaunchState()`, so nothing here touches an inclusion flag after the
    /// indexer is built.
    func testKimiLaunchPhaseEmissionUpdatesLaunchState() throws {
        let kimiPhase = CurrentValueSubject<LaunchPhase, Never>(.idle)
        var handles = FakeProviderHandles.allReady()
        handles[.kimi] = FakeProviderHandles.handle(launchPhase: kimiPhase)

        let suiteName = "KimiLaunchPhaseEmission-\(UUID().uuidString)"
        let scratch = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { scratch.removePersistentDomain(forName: suiteName) }
        // Only kimi is enabled: every other source folds to `.ready` in `updateLaunchState`,
        // and no source flips off→on except (possibly) kimi itself.
        for source in SessionSource.allCases {
            scratch.set(source == .kimi, forKey: AgentEnablement.enablementKey(for: source))
        }

        let unified = UnifiedSessionIndexer(handles: handles)
        let savedIncludeKimi = unified.includeKimi
        defer { unified.includeKimi = savedIncludeKimi }
        unified.includeKimi = true
        unified.syncAgentEnablementFromDefaults(defaults: scratch)

        // Inclusion and enablement changes each recompute the launch state through their own
        // subscriptions, so they are drained to quiescence *before* the phase is pushed —
        // otherwise a trailing side-channel emission would pick the new phase up and this
        // test would pass even with kimi missing from the launchPhase fold (it did, first
        // time round). After this drain the fold is the only thing that can move it.
        drain(seconds: 0.6)
        XCTAssertEqual(unified.launchState.sourcePhases[.kimi], .idle,
                       "kimi must be enabled, included and observed before the emission under test")

        kimiPhase.send(.scanning)

        XCTAssertTrue(waitForLaunchPhase(.scanning, source: .kimi, on: unified),
                      "kimi's launchPhase emission never reached launchState; got \(String(describing: unified.launchState.sourcePhases[.kimi]))")

        kimiPhase.send(.ready)
        XCTAssertTrue(waitForLaunchPhase(.ready, source: .kimi, on: unified),
                      "kimi never returned to .ready; got \(String(describing: unified.launchState.sourcePhases[.kimi]))")
    }

    func testNewSessionMonitorStartsInactiveAndSurvivesActivationEdges() {
        let unified = UnifiedSessionIndexer(handles: FakeProviderHandles.allReady())
        TranscriptScrollSignal.shared.noteScroll()
        defer { unified.debugCancelNewSessionMonitor() }

        unified.setAppActive(false)
        XCTAssertEqual(unified.debugNewSessionMonitorStartCount(), 1,
                       "the initial inactive state still needs a background monitor")

        unified.setAppActive(true)
        unified.setAppActive(false)
        unified.setAppActive(true)
        XCTAssertEqual(unified.debugNewSessionMonitorStartCount(), 1,
                       "activation edges must not restart and reset the monitor cadence")
    }

    func testShouldRunInteractiveCatchUpDebouncesWithinWindow() {
        let t0 = Date(timeIntervalSince1970: 1_700_000_000)
        XCTAssertTrue(UnifiedSessionIndexer.shouldRunInteractiveCatchUp(lastRunAt: nil, now: t0, minInterval: 20))
        XCTAssertFalse(UnifiedSessionIndexer.shouldRunInteractiveCatchUp(lastRunAt: t0, now: t0.addingTimeInterval(19.9), minInterval: 20))
        XCTAssertTrue(UnifiedSessionIndexer.shouldRunInteractiveCatchUp(lastRunAt: t0, now: t0.addingTimeInterval(20), minInterval: 20))
        XCTAssertTrue(UnifiedSessionIndexer.shouldRunInteractiveCatchUp(lastRunAt: t0, now: t0.addingTimeInterval(60), minInterval: 20))
    }

    func testFocusedSessionMonitorStopsWhenAppInactiveAndResumesWhenActive() {
        let unified = UnifiedSessionIndexer(handles: FakeProviderHandles.allReady())
        defer { unified.debugCancelNewSessionMonitor() }

        let session = Session(
            id: "codex-focused-test",
            source: .codex,
            startTime: Date(),
            endTime: Date(),
            model: "gpt-5",
            filePath: "/tmp/nonexistent-codex-focused-test.jsonl",
            eventCount: 1,
            events: []
        )

        unified.setAppActive(false)
        unified.setFocusedSession(session)
        XCTAssertFalse(unified.debugFocusedSessionMonitorIsRunning(),
                       "focused transcript monitor must not poll while app is in background")

        unified.setAppActive(true)
        XCTAssertTrue(unified.debugFocusedSessionMonitorIsRunning(),
                      "focused transcript monitor should resume when app becomes active")

        unified.setAppActive(false)
        XCTAssertFalse(unified.debugFocusedSessionMonitorIsRunning(),
                       "focused transcript monitor must cancel when app resigns active")
    }

    /// Runs the main run loop for `seconds` so every queued Combine delivery, debounced
    /// recompute and `publishAfterCurrentUpdate` hop lands before the next assertion.
    private func drain(seconds: TimeInterval) {
        let deadline = Date().addingTimeInterval(seconds)
        while Date() < deadline {
            RunLoop.current.run(until: Date().addingTimeInterval(0.02))
        }
    }

    /// `updateLaunchState` publishes through `publishAfterCurrentUpdate` (two main-queue
    /// hops), so the assertion has to spin the run loop rather than read straight through.
    private func waitForLaunchPhase(_ phase: LaunchPhase,
                                    source: SessionSource,
                                    on unified: UnifiedSessionIndexer,
                                    timeout: TimeInterval = 3) -> Bool {
        waitForCondition(timeout: timeout) {
            unified.launchState.sourcePhases[source] == phase
        }
    }

    private func waitForCondition(timeout: TimeInterval = 3,
                                  condition: () -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if condition() { return true }
            RunLoop.current.run(until: Date().addingTimeInterval(0.01))
        }
        return condition()
    }
}

// MARK: - Test support

/// Twelve synthetic `ProviderHandle`s, so a `UnifiedSessionIndexer` can be built without a
/// single real provider indexer (and therefore without touching the developer's session
/// directories). Each handle is backed by `CurrentValueSubject`s so every array fold in the
/// indexer has a value from every source immediately — `combineLatestArray` emits nothing
/// until all of its upstreams have produced.
@MainActor
enum FakeProviderHandles {
    /// One handle per source, all idle/ready-ish and inert: `refresh` and
    /// `reloadFocusedSession` do nothing.
    static func allReady() -> [SessionSource: UnifiedSessionIndexer.ProviderHandle] {
        Dictionary(uniqueKeysWithValues: SessionSource.allCases.map {
            ($0, handle(launchPhase: CurrentValueSubject<LaunchPhase, Never>(.ready)))
        })
    }

    static func handle(allSessions: CurrentValueSubject<[Session], Never> = CurrentValueSubject<[Session], Never>([]),
                       launchPhase: CurrentValueSubject<LaunchPhase, Never>)
        -> UnifiedSessionIndexer.ProviderHandle {
        UnifiedSessionIndexer.ProviderHandle(
            allSessions: allSessions.eraseToAnyPublisher(),
            isIndexing: CurrentValueSubject<Bool, Never>(false).eraseToAnyPublisher(),
            isProcessingTranscripts: CurrentValueSubject<Bool, Never>(false).eraseToAnyPublisher(),
            filesProcessed: CurrentValueSubject<Int, Never>(0).eraseToAnyPublisher(),
            totalFiles: CurrentValueSubject<Int, Never>(0).eraseToAnyPublisher(),
            indexingError: CurrentValueSubject<String?, Never>(nil).eraseToAnyPublisher(),
            launchPhase: launchPhase.eraseToAnyPublisher(),
            currentSessions: { allSessions.value },
            currentIsIndexing: { false },
            currentLaunchPhase: { launchPhase.value },
            searchIdentitySnapshots: .notApplicable,
            refresh: { _, _, _ in },
            reloadFocusedSession: { _, _, _ in }
        )
    }
}

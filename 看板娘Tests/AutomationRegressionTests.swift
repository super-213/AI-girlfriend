import Foundation
import Testing
@testable import 看板娘

@MainActor
struct AutomationRegressionTests {
    @Test
    func shortMonthsAndLeapYearsPreserveAnchor() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(secondsFromGMT: 0))
        func date(_ year: Int, _ month: Int, _ day: Int) throws -> Date {
            try #require(calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 9)))
        }
        let january = try date(2026, 1, 31)
        let february = try date(2026, 2, 28)
        let march = try date(2026, 3, 31)
        #expect(AutomationFrequency.monthly.nextRunDate(after: january, anchoredAt: january, calendar: calendar) == february)
        #expect(AutomationFrequency.monthly.nextRunDate(after: february, anchoredAt: january, calendar: calendar) == march)
        let leapDay = try date(2024, 2, 29)
        let before = try date(2028, 2, 28)
        let nextLeapDay = try date(2028, 2, 29)
        #expect(AutomationFrequency.yearly.nextRunDate(after: before, anchoredAt: leapDay, calendar: calendar) == nextLeapDay)
    }

    @Test
    func loadingOldMonthlySchedulesCorrectsDriftAndPreservesDeferrals() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(secondsFromGMT: 0))
        let january = try #require(calendar.date(from: DateComponents(year: 2026, month: 1, day: 31, hour: 9)))
        let february = try #require(calendar.date(byAdding: .month, value: 1, to: january))
        let drifted = try #require(calendar.date(byAdding: .month, value: 1, to: february))
        let expected = try #require(calendar.date(byAdding: .month, value: 2, to: january))
        var flow = AutomationFlow.makeDefault(now: january)
        flow.prompt = "检查"
        flow.frequency = .monthly
        flow.lastRunAt = february
        flow.updatedAt = february
        flow.nextRunAt = drifted
        var deferred = flow
        deferred.id = UUID()
        deferred.nextRunAt = drifted.addingTimeInterval(60)
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(try JSONEncoder().encode([flow, deferred]), forKey: AutomationStorageKeys.flows)
        let store = AutomationStore(defaults: defaults, calendar: calendar)
        #expect(store.automation(id: flow.id)?.nextRunAt == expected)
        #expect(store.automation(id: deferred.id)?.nextRunAt == deferred.nextRunAt)
    }

    @Test
    func schedulerChangesPreserveDraftAndDeletionSelectsNextFlow() {
        var selected = AutomationFlow.makeDefault()
        var other = AutomationFlow.makeDefault()
        let original = [selected, other]
        var draft = AutomationDraft()
        draft.synchronize(with: original)
        draft.prompt = "正在编辑"
        selected.lastRunAt = .now
        other.nextRunAt = .distantFuture
        draft.synchronize(with: [selected, other], previous: original)
        #expect(draft.automationID == selected.id)
        #expect(draft.prompt == "正在编辑")
        draft.synchronize(with: [other], previous: [selected, other])
        #expect(draft == AutomationDraft(automation: other))
    }

    @Test
    func pendingApprovalPreservesOneShot() throws {
        let suite = "automation-regression-" + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = AutomationStore(defaults: defaults)
        store.addAutomation()
        var flow = try #require(store.automations.first)
        flow.prompt = "执行一次"
        flow.frequency = .runOnce
        flow.scheduledAt = .distantFuture
        store.updateAutomation(flow)
        let original = store.automation(id: flow.id)
        let coordinator = PetStateCoordinator()
        let backend = PetViewBackend(
            automationStore: store,
            conversationStore: DialogConversationStore(defaults: defaults),
            stateCoordinator: coordinator
        )
        let service = PetControlService(automationStore: store, defaults: defaults)
        service.register(petViewBackend: backend)
        let runID = UUID()
        coordinator.send(.conversationStarted(runID))
        coordinator.send(.commandConfirmationRequested(runID))
        do {
            _ = try service.runAutomation(RunAutomationRequest(id: flow.id))
            Issue.record("等待确认期间不应接受新的自动化")
        } catch let error as PetControlError {
            #expect(error.code == .busy)
        }
        #expect(store.automation(id: flow.id) == original)
    }

    @Test
    func attachmentsGrantOnlyAcceptedPaths() throws {
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let backend = PetViewBackend(
            automationStore: AutomationStore(defaults: defaults),
            conversationStore: DialogConversationStore(defaults: defaults)
        )
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let files = (0..<9).map { directory.appendingPathComponent(String($0)) }
        for file in files { try Data().write(to: file) }
        defaults.set(true, forKey: AgentWorkspaceSettings.requireDirectoryAuthorizationKey)
        let accessStore = AgentFileAccessStore(defaults: defaults)
        let added = backend.attachFiles(files, accessStore: accessStore)
        #expect(added == 8)
        #expect(files.prefix(8).allSatisfy { accessStore.canRead($0.path) })
        #expect(!accessStore.canRead(files[8].path))
        #expect(!accessStore.canWrite(files[8].path))
    }
}

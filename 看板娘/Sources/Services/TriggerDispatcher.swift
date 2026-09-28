// User-configured action execution shared by Agent tools and scheduled runs.

import Foundation

extension Notification.Name {
    static let petAudioDidStart = Notification.Name("petAudioDidStart")
    static let petAudioDidFinish = Notification.Name("petAudioDidFinish")
    static let configuredActionDidFinish = Notification.Name("configuredActionDidFinish")
}

enum TriggerHandlingResult: Equatable {
    case executed(String)
    case failed(String)
}

@MainActor
final class TriggerDispatcher {
    static let shared = TriggerDispatcher()

    private let store: TriggerStore
    private let registry: TriggerActionRegistry

    init(store: TriggerStore = .shared, registry: TriggerActionRegistry = .shared) {
        self.store = store
        self.registry = registry
    }

    func runEnabledTrigger(id triggerId: UUID) -> TriggerHandlingResult {
        guard let trigger = store.trigger(id: triggerId) else {
            return .failed("未找到指定工具")
        }
        guard trigger.isEnabled else {
            return .failed("工具未启用")
        }
        guard let module = registry.module(for: trigger.action.type) else {
            return .failed("动作模块未安装：\(trigger.action.type.rawValue)")
        }
        guard module.isConfigured(trigger.action) else {
            return .failed(module.missingConfigurationMessage)
        }

        stopActiveRunsIfNeeded(for: module)
        let run = store.beginRun(triggerId: trigger.id, type: .start)
        store.updateRun(run.id, triggerId: trigger.id, status: .executing)

        do {
            let execution = try module.execute(
                configuration: trigger.action,
                triggerID: trigger.id,
                runID: run.id
            ) { [weak self] result in
                guard let self,
                      self.store.runtimeStates[trigger.id]?.currentRunId == run.id,
                      self.store.runtimeStates[trigger.id]?.status == .executing else { return }
                switch result {
                case .success:
                    self.store.updateRun(run.id, triggerId: trigger.id, status: .succeeded)
                case .failure(let error):
                    self.store.updateRun(run.id, triggerId: trigger.id, status: .failed, errorMessage: error.localizedDescription)
                }
                NotificationCenter.default.post(name: .configuredActionDidFinish, object: trigger.id)
            }
            if case .completed = execution {
                store.updateRun(run.id, triggerId: trigger.id, status: .succeeded)
            }
            return .executed("已执行：\(trigger.normalizedTitle)")
        } catch {
            let message = error.localizedDescription
            store.updateRun(run.id, triggerId: trigger.id, status: .failed, errorMessage: message)
            return .failed(message)
        }
    }

    func stopEnabledTrigger(id triggerId: UUID) -> TriggerHandlingResult {
        guard let trigger = store.trigger(id: triggerId), trigger.isEnabled else {
            return .failed("工具不存在或未启用")
        }
        guard let module = registry.module(for: trigger.action.type), module.supportsStop else {
            return .failed("此动作不支持停止")
        }

        guard store.runtimeStates[trigger.id]?.status == .executing,
              let previousRunId = store.runtimeStates[trigger.id]?.currentRunId else {
            return .failed("此工具当前没有运行")
        }
        module.stop(triggerID: trigger.id, runID: previousRunId)
        store.updateRun(previousRunId, triggerId: trigger.id, status: .terminated)
        NotificationCenter.default.post(name: .configuredActionDidFinish, object: trigger.id)
        let run = store.beginRun(triggerId: trigger.id, type: .stop)
        store.updateRun(run.id, triggerId: trigger.id, status: .terminated)
        return .executed("已停止：\(trigger.normalizedTitle)")
    }

    private func stopActiveRunsIfNeeded(for startingModule: any TriggerActionModule) {
        guard let group = startingModule.exclusivityGroup else { return }
        let activeRuns = store.runtimeStates.values.filter { $0.status == .executing }
        for active in activeRuns {
            guard let runID = active.currentRunId,
                  let trigger = store.trigger(id: active.triggerId),
                  let module = registry.module(for: trigger.action.type),
                  module.exclusivityGroup == group,
                  module.supportsStop else { continue }
            module.stop(triggerID: trigger.id, runID: runID)
            store.updateRun(runID, triggerId: trigger.id, status: .terminated)
            NotificationCenter.default.post(name: .configuredActionDidFinish, object: trigger.id)
        }
    }
}

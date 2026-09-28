import Foundation
import SwiftUI
import Testing
@testable import 看板娘

@MainActor
private final class ExampleActionModule: TriggerActionModule {
    let type = TriggerActionType(rawValue: "exampleAction")
    let title = "示例动作"
    let symbolName = "sparkle"
    let missingConfigurationMessage = "缺少示例参数"
    private(set) var executionCount = 0

    func makeDefaultConfiguration() -> TriggerActionConfiguration {
        TriggerActionConfiguration(type: type)
    }

    func isConfigured(_ configuration: TriggerActionConfiguration) -> Bool {
        configuration.type == type && configuration.payload != nil
    }

    func editor(configuration: Binding<TriggerActionConfiguration>) -> AnyView {
        AnyView(Text("示例动作设置"))
    }

    func execute(
        configuration: TriggerActionConfiguration,
        triggerID: UUID,
        runID: UUID,
        onCompletion: @escaping @MainActor (Result<Void, Error>) -> Void
    ) throws -> TriggerActionExecution {
        executionCount += 1
        return .completed
    }
}

struct ConfiguredActionModuleTests {
    @Test
    func oldMP3ConfigurationRemainsReadable() throws {
        let legacyJSON = Data(#"{"type":"playAudio","audioFileName":"old.mp3"}"#.utf8)
        let configuration = try JSONDecoder().decode(TriggerActionConfiguration.self, from: legacyJSON)

        #expect(configuration.type == .playAudio)
        #expect(configuration.audioFileName == "old.mp3")
        #expect(configuration.payload == nil)

        let encoded = try JSONEncoder().encode(configuration)
        let object = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        #expect(object["type"] as? String == "playAudio")

        let oldDefinition: [String: Any] = [
            "id": UUID().uuidString,
            "title": "旧触发器",
            "isEnabled": true,
            "inputDescription": "播放音乐",
            "startKeyword": "TRIGGER_PLAY_MP3_OLD",
            "action": ["type": "playAudio", "audioFileName": "old.mp3"],
            "stopInputDescription": "停止音乐",
            "stopKeyword": "TRIGGER_STOP_MP3_OLD",
            "createdAt": 0,
            "updatedAt": 0
        ]
        let oldData = try JSONSerialization.data(withJSONObject: oldDefinition)
        let restored = try JSONDecoder().decode(TriggerDefinition.self, from: oldData)
        #expect(restored.action.type == .playAudio)
        #expect(restored.inputDescription == "播放音乐")
    }

    @Test @MainActor
    func registeredModuleCanExecuteWithoutDispatcherChanges() throws {
        let suiteName = "ConfiguredActionModuleTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let module = ExampleActionModule()
        let registry = TriggerActionRegistry()
        registry.register(module)
        #expect(registry.modules.map(\.type) == [module.type])

        let store = TriggerStore(defaults: defaults)
        var definition = TriggerDefinition.makeDefault()
        definition.title = "示例"
        definition.inputDescription = "运行示例动作"
        definition.action = module.makeDefaultConfiguration()
        definition.action.payload = Data("saved".utf8)
        store.addTrigger(definition)

        let dispatcher = TriggerDispatcher(store: store, registry: registry)
        #expect(dispatcher.runEnabledTrigger(id: definition.id) == .executed("已执行：示例"))
        #expect(module.executionCount == 1)
        #expect(store.runtimeStates[definition.id]?.status == .succeeded)

        let listTool = ListConfiguredActionsTool(store: store, registry: registry)
        var listResult: AgentToolExecutionResult?
        listTool.execute(arguments: [:]) { listResult = $0 }
        let catalogData = try #require(listResult?.content.data(using: .utf8))
        let catalog = try #require(JSONSerialization.jsonObject(with: catalogData) as? [[String: Any]])
        #expect(catalog.first?["id"] as? String == definition.id.uuidString)

        let runTool = RunConfiguredActionTool(store: store, dispatcher: dispatcher, registry: registry)
        let arguments = ["id": definition.id.uuidString]
        #expect(!runTool.requiresConfirmation(arguments: arguments))
        var result: AgentToolExecutionResult?
        runTool.execute(arguments: arguments) { result = $0 }
        #expect(result?.isError == false)
        #expect(module.executionCount == 2)
    }
}

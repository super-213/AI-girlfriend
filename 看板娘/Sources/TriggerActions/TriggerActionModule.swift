import Foundation
import SwiftUI

enum TriggerActionExecution {
    case completed
    case running
}

/// One module owns its settings UI, validation, execution, and optional stop behavior.
/// The editor and dispatcher use this contract without knowing action-specific fields.
@MainActor
protocol TriggerActionModule: AnyObject {
    var type: TriggerActionType { get }
    var title: String { get }
    var symbolName: String { get }
    var supportsStop: Bool { get }
    var requiresConfirmation: Bool { get }
    var exclusivityGroup: String? { get }
    var missingConfigurationMessage: String { get }

    func makeDefaultConfiguration() -> TriggerActionConfiguration
    func isConfigured(_ configuration: TriggerActionConfiguration) -> Bool
    func editor(configuration: Binding<TriggerActionConfiguration>) -> AnyView
    func execute(
        configuration: TriggerActionConfiguration,
        triggerID: UUID,
        runID: UUID,
        onCompletion: @escaping @MainActor (Result<Void, Error>) -> Void
    ) throws -> TriggerActionExecution
    func stop(triggerID: UUID, runID: UUID?)
}

extension TriggerActionModule {
    var supportsStop: Bool { false }
    var requiresConfirmation: Bool { false }
    var exclusivityGroup: String? { nil }
    func stop(triggerID: UUID, runID: UUID?) {}
}

@MainActor
final class TriggerActionRegistry {
    static let shared = TriggerActionRegistry(modules: [MP3PlaybackActionModule()])

    private(set) var modules: [any TriggerActionModule]

    init(modules: [any TriggerActionModule] = []) {
        self.modules = modules
    }

    /// A new module needs only one registration call; all editor and runtime
    /// choices are derived from this catalog.
    func register(_ module: any TriggerActionModule) {
        modules.removeAll { $0.type == module.type }
        modules.append(module)
    }

    func module(for type: TriggerActionType) -> (any TriggerActionModule)? {
        modules.first { $0.type == type }
    }
}

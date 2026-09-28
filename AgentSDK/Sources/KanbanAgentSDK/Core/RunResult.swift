import Foundation

public struct AgentUsage: Codable, Equatable, Sendable {
    public var inputTokens: Int
    public var outputTokens: Int
    public var totalTokens: Int
    public var cachedTokens: Int?
    public var cacheCreationTokens: Int?
    public var cacheWriteTokens: Int?

    public init(
        inputTokens: Int,
        outputTokens: Int,
        totalTokens: Int,
        cachedTokens: Int? = nil,
        cacheCreationTokens: Int? = nil,
        cacheWriteTokens: Int? = nil
    ) {
        self.inputTokens = inputTokens
        self.outputTokens = outputTokens
        self.totalTokens = totalTokens
        self.cachedTokens = cachedTokens
        self.cacheCreationTokens = cacheCreationTokens
        self.cacheWriteTokens = cacheWriteTokens
    }

    public static let zero = AgentUsage(inputTokens: 0, outputTokens: 0, totalTokens: 0)

    public mutating func add(_ other: AgentUsage?) {
        guard let other else { return }
        inputTokens += other.inputTokens
        outputTokens += other.outputTokens
        totalTokens += other.totalTokens
        if let value = other.cachedTokens {
            cachedTokens = (cachedTokens ?? 0) + value
        }
        if let value = other.cacheCreationTokens {
            cacheCreationTokens = (cacheCreationTokens ?? 0) + value
        }
        if let value = other.cacheWriteTokens {
            cacheWriteTokens = (cacheWriteTokens ?? 0) + value
        }
    }
}

public struct RunResult<Output: Sendable>: Sendable {
    public let runID: UUID
    public let finalOutput: Output?
    public let history: [AgentItem]
    public let newItems: [AgentItem]
    public let lastAgentID: String
    public let usage: AgentUsage
    public let rawResponses: [ModelResponse]
    public let guardrailResults: [GuardrailResult]
    public let interruptions: [AgentInterruption]
    public let resumableState: RunState?
}

public struct AgentRun<Output: Sendable>: Sendable {
    public let events: AsyncThrowingStream<AgentRunEvent, Error>
    public let result: Task<RunResult<Output>, Error>

    public func cancel() {
        result.cancel()
    }
}

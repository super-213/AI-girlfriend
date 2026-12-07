import Foundation
import XCTest
@testable import KanbanAgentSDK

private struct DiscoveryTestProvider: AgentModelProvider {
    let id = "discovery-test"
    let capabilities = ModelCapabilities.chatCompletions
    let respond: @Sendable (ModelRequest) -> ModelResponse

    func streamResponse(request: ModelRequest) -> AsyncThrowingStream<ModelStreamEvent, Error> {
        AsyncThrowingStream {
            $0.yield(.completed(respond(request)))
            $0.finish()
        }
    }
}

private struct DiscoveryTestTransport: AgentHTTPTransport {
    let respond: @Sendable (URLRequest) throws -> String

    func streamLines(request: URLRequest, runID: UUID) -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream {
            do {
                $0.yield("data: " + (try respond(request)))
                $0.finish()
            } catch {
                $0.finish(throwing: error)
            }
        }
    }

    func cancel(runID: UUID) async {}
}

final class ToolDiscoveryTests: XCTestCase {
    private static let saveNote = ToolDefinition(
        name: "save_note",
        description: "Save a note.",
        parameters: .object([
            "type": .string("object"),
            "properties": .object([:]),
            "required": .array([]),
            "additionalProperties": .bool(false)
        ])
    )
    private static let notes = ToolNamespace(
        name: "notes", description: "Save personal notes.", toolNames: ["save_note"]
    )

    func testLocalDiscoveryWaitsUntilTheNextModelTurnAndSurvivesApproval() async throws {
        let provider = DiscoveryTestProvider { request in
            let names = request.tools.map(\.name)
            let results = request.items.compactMap { item -> ToolResultItem? in
                guard case .toolResult(let result) = item else { return nil }
                return result
            }
            XCTAssertTrue(request.deferredToolNamespaces.isEmpty)
            if results.isEmpty {
                XCTAssertEqual(names, ["read_note", "discover_tools"])
                return ModelResponse(content: "", toolCalls: [
                    ToolCallItem(id: "discover", name: "discover_tools", arguments: #"{"namespace":"notes"}"#),
                    ToolCallItem(id: "too-early", name: "save_note", arguments: "{}")
                ])
            }
            XCTAssertEqual(names, ["save_note", "read_note", "discover_tools"])
            XCTAssertEqual(results.first { $0.toolCallID == "too-early" }?.isError, true)
            if let saved = results.first(where: { $0.toolCallID == "approved-call" }) {
                XCTAssertEqual(saved.content, "saved")
                return ModelResponse(content: "done")
            }
            return ModelResponse(content: "", toolCalls: [
                ToolCallItem(id: "approved-call", name: "save_note", arguments: "{}")
            ])
        }
        let session = MemoryAgentSession()
        let agent = AgentDefinition<Void, String>(
            id: "test",
            name: "Test",
            instructions: .fixed("Help with notes."),
            tools: [
                AnyAgentTool(definition: Self.saveNote, behavior: .mutating) { _, _ in
                    ToolInvocationOutput(content: "saved")
                },
                AnyAgentTool(definition: ToolDefinition(name: "read_note", description: "Read a note.")) { _, _ in
                    ToolInvocationOutput(content: "read")
                }
            ],
            toolNamespaces: [Self.notes]
        )
        let runner = AgentRunner(provider: provider)
        let run = runner.run(agent: agent, input: AgentInput("Save this"), context: (), session: session)
        let paused = try await run.result.value
        let state = try XCTUnwrap(paused.resumableState)
        XCTAssertEqual(state.loadedToolNames, ["save_note"])
        let interruption = try XCTUnwrap(paused.interruptions.first)
        XCTAssertEqual(interruption.toolCall.id, "approved-call")

        let decoded = try JSONDecoder().decode(RunState.self, from: JSONEncoder().encode(state))
        let reopened = MemoryAgentSession(id: decoded.sessionID, items: decoded.completedItems, runState: decoded)
        let resumed = runner.resume(
            agent: agent, from: decoded, decisions: [interruption.id: .approved], context: (), session: reopened
        )
        let completed = try await resumed.result.value
        XCTAssertEqual(completed.finalOutput, "done")
    }

    func testHostedResponsesUsesNamespacesAndReplaysSearchAndFunctionOutput() async throws {
        let endpoint = try XCTUnwrap(URL(string: "https://api.openai.com/v1/responses"))
        let transport = DiscoveryTestTransport { request in
            let body = try XCTUnwrap(request.httpBody)
            let payload = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
            let tools = try XCTUnwrap(payload["tools"] as? [[String: Any]])
            XCTAssertEqual(tools.compactMap { $0["type"] as? String }, ["namespace", "tool_search"])
            XCTAssertEqual(payload["parallel_tool_calls"] as? Bool, false)
            let functions = try XCTUnwrap(tools.first?["tools"] as? [[String: Any]])
            XCTAssertEqual(functions.first?["name"] as? String, "save_note")
            XCTAssertEqual(functions.first?["defer_loading"] as? Bool, true)
            let input = try XCTUnwrap(payload["input"] as? [[String: Any]])
            if input.count == 1 {
                return #"""
                {"type":"response.completed","response":{"id":"first","output":[
                  {"type":"tool_search_call","execution":"server","status":"completed","arguments":{"paths":["notes"]}},
                  {"type":"tool_search_output","execution":"server","status":"completed","tools":[
                    {"type":"namespace","name":"notes","tools":[{"type":"function","name":"save_note"}]}
                  ]},
                  {"type":"function_call","call_id":"save","name":"save_note","namespace":"notes","arguments":"{}"}
                ]}}
                """#.replacingOccurrences(of: "\n", with: "")
            }
            XCTAssertEqual(input.compactMap { $0["type"] as? String }, [
                "message", "tool_search_call", "tool_search_output", "function_call", "function_call_output"
            ])
            XCTAssertEqual(input.last?["namespace"] as? String, "notes")
            XCTAssertEqual(input.last?["output"] as? String, "saved")
            return #"{"type":"response.completed","response":{"id":"second","output":[{"type":"message","content":[{"type":"output_text","text":"done"}]}]}}"#
        }
        let provider = OpenAIResponsesProvider(
            configuration: AgentProviderConfiguration(id: "openai", endpoint: endpoint, model: "gpt-5.4"),
            transport: transport
        )
        XCTAssertFalse(provider.supportsHostedToolSearch(for: AgentModelConfiguration(modelID: "gpt-5.2")))
        let agent = AgentDefinition<Void, String>(
            id: "test",
            name: "Test",
            instructions: .fixed("Help with notes."),
            tools: [AnyAgentTool(definition: Self.saveNote) { _, _ in ToolInvocationOutput(content: "saved") }],
            toolNamespaces: [Self.notes]
        )
        let run = AgentRunner(provider: provider).run(
            agent: agent, input: AgentInput("Save this"), context: (), session: MemoryAgentSession()
        )
        let result = try await run.result.value
        XCTAssertEqual(result.finalOutput, "done")
    }

    func testBudgetCountsOnlyVisibleDefinitionsAndRespectsExplicitAttachment() {
        let definition = Self.saveNote
        var hosted = ToolExposure(namespaces: [Self.notes], supportsHostedSearch: true)
        XCTAssertFalse(hosted.budgetDefinitions([definition]).contains(definition))
        XCTAssertEqual(hosted.requestDefinitions([definition]), [definition])
        XCTAssertFalse(hosted.permits(ToolCallItem(
            id: "hidden", name: definition.name, arguments: "{}", namespace: "notes"
        )))
        let local = ToolExposure(namespaces: [Self.notes], supportsHostedSearch: false)
        XCTAssertEqual(local.budgetDefinitions([definition]).map(\.name), ["discover_tools"])

        hosted = ToolExposure(
            namespaces: [Self.notes], supportsHostedSearch: true, initiallyAvailableToolNames: [definition.name]
        )
        XCTAssertTrue(hosted.hostedNamespaces.isEmpty)
        XCTAssertEqual(hosted.budgetDefinitions([definition]), [definition])
        XCTAssertTrue(hosted.permits(ToolCallItem(id: "attached", name: definition.name, arguments: "{}")))
    }

    @MainActor
    func testResponsesFallbackLoadsMultipleNamespacesAndMeasuresEachAttempt() async throws {
        let endpoint = try XCTUnwrap(URL(string: "https://api.openai.com/v1/responses"))
        let transport = DiscoveryTestTransport { request in
            let body = try XCTUnwrap(request.httpBody)
            let payload = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
            let tools = try XCTUnwrap(payload["tools"] as? [[String: Any]])
            let input = try XCTUnwrap(payload["input"] as? [[String: Any]])
            let names = tools.compactMap { $0["name"] as? String }
            if tools.contains(where: { $0["type"] as? String == "tool_search" }) {
                XCTAssertEqual(input.count, 1)
                return #"{"error":{"type":"invalid_request_error","message":"tool_search is not supported by this model.","param":"tools[2].type","code":"unsupported_value"}}"#
            }
            if input.count == 1 {
                XCTAssertEqual(names, ["discover_tools"])
                return #"{"type":"response.completed","response":{"output":[{"type":"function_call","call_id":"discover","name":"discover_tools","arguments":"{\"namespaces\":[\"notes\",\"labels\",\"notes\"]}"}],"usage":{"input_tokens":10,"output_tokens":2,"total_tokens":12,"input_tokens_details":{"cached_tokens":3}}}}"#
            }
            XCTAssertEqual(names, ["save_note", "list_labels", "discover_tools"])
            XCTAssertEqual(input.last?["call_id"] as? String, "discover")
            return #"{"type":"response.completed","response":{"output":[{"type":"message","content":[{"type":"output_text","text":"done"}]}],"usage":{"input_tokens":20,"output_tokens":3,"total_tokens":23}}}"#
        }
        let baseProvider = OpenAIResponsesProvider(
            configuration: AgentProviderConfiguration(id: "openai", endpoint: endpoint, model: "gpt-5.4"),
            transport: transport
        )
        XCTAssertFalse(baseProvider.supportsHostedToolSearch(for: AgentModelConfiguration(modelID: "gpt-5.4-nano")))
        let wrapped = ToolCallNormalizingModelProvider(base: baseProvider) { $0 }
        let agent = AgentDefinition<Void, String>(
            id: "test", name: "Test", instructions: .fixed("Help with notes and labels."),
            tools: [
                AnyAgentTool(definition: Self.saveNote) { _, _ in ToolInvocationOutput(content: "saved") },
                AnyAgentTool(definition: ToolDefinition(name: "list_labels", description: "List labels.")) { _, _ in
                    ToolInvocationOutput(content: "labels")
                }
            ],
            toolNamespaces: [
                Self.notes,
                ToolNamespace(name: "labels", description: "Browse labels.", toolNames: ["list_labels"])
            ]
        )
        let run = AgentRunner(provider: wrapped).run(
            agent: agent, input: AgentInput("Use notes and labels"), context: (), session: MemoryAgentSession(),
            configuration: RunConfiguration(maxTurns: 2, retryPolicy: .none)
        )
        let result = try await run.result.value
        XCTAssertEqual(result.finalOutput, "done")
        var measurements: [ModelRequestMeasurement] = []
        var turns: [Int] = []
        for try await event in run.events {
            if case .modelRequestMeasured(let measurement) = event { measurements.append(measurement) }
            if case .modelStarted(let snapshot) = event { turns.append(snapshot.turn) }
        }
        XCTAssertEqual(turns, [1, 2])
        XCTAssertEqual(measurements.map(\.toolLoadingMode), [.hosted, .local, .local])
        XCTAssertEqual(measurements.map(\.completed), [false, true, true])
        XCTAssertEqual(measurements.map(\.uncachedInputTokens), [nil, 7, nil])
        XCTAssertTrue(measurements.allSatisfy { ($0.bodyBytes ?? 0) > 0 })
        var sample = AgentToolLoadingSample()
        measurements.forEach { sample.record($0) }
        XCTAssertEqual(sample.cohort, "fallback")
        XCTAssertEqual(sample.requestCount, 3)
        XCTAssertEqual(sample.measuredUncachedCount, 1)

        let suite = "AgentToolLoadingMetricsTests.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        AgentToolLoadingMetricsStore.record(sample, provider: "OpenAI", model: "gpt-5.4", defaults: defaults)
        let metrics = try XCTUnwrap(AgentToolLoadingMetricsStore.load(defaults: defaults)["openai|gpt-5.4"]?["fallback"])
        XCTAssertEqual(metrics.runs, 1)
        XCTAssertEqual(metrics.measuredBodyCount, 3)
        XCTAssertEqual(metrics.uncachedTokens, 7)
        XCTAssertGreaterThanOrEqual(try XCTUnwrap(metrics.p95Milliseconds), 0)
    }

    func testDiscoveryRejectsUnknownGroupsAtomicallyAndSupportsEagerBaseline() async throws {
        var exposure = ToolExposure(namespaces: [Self.notes], supportsHostedSearch: false)
        let invalid = exposure.discover(ToolCallItem(
            id: "mixed", name: "discover_tools", arguments: #"{"namespaces":["notes","unknown"]}"#
        ))
        XCTAssertTrue(invalid.isError)
        XCTAssertTrue(exposure.loadedToolNames.isEmpty)
        XCTAssertFalse(AgentProviderWireSupport.rejectsHostedToolSearch([
            "message": "Invalid schema for tool_search", "param": "tools[0].parameters", "code": "invalid_value"
        ]))

        let provider = DiscoveryTestProvider { request in
            XCTAssertEqual(request.tools.map(\.name), ["save_note"])
            XCTAssertTrue(request.deferredToolNamespaces.isEmpty)
            return ModelResponse(content: "done")
        }
        let agent = AgentDefinition<Void, String>(
            id: "test", name: "Test", instructions: .fixed("Help with notes."),
            tools: [AnyAgentTool(definition: Self.saveNote) { _, _ in ToolInvocationOutput(content: "saved") }],
            toolNamespaces: [Self.notes]
        )
        let run = AgentRunner(provider: provider).run(
            agent: agent, input: AgentInput("Hello"), context: (), session: MemoryAgentSession(),
            configuration: RunConfiguration(toolDiscoveryEnabled: false)
        )
        let result = try await run.result.value
        XCTAssertEqual(result.finalOutput, "done")
    }

    func testLiveResponsesToolSearchReadOnly() async throws {
        let environment = ProcessInfo.processInfo.environment
        try XCTSkipUnless(environment["KANBAN_LIVE_TOOL_SEARCH_TEST"] == "1", "Live API test requires opt-in.")
        guard let key = environment["OPENAI_API_KEY"], !key.isEmpty else {
            throw XCTSkip("OPENAI_API_KEY is not configured.")
        }
        let endpoint = try XCTUnwrap(URL(string: "https://api.openai.com/v1/responses"))
        let provider = OpenAIResponsesProvider(configuration: AgentProviderConfiguration(
            id: "openai", endpoint: endpoint, model: environment["KANBAN_LIVE_TOOL_SEARCH_MODEL"] ?? "gpt-5.4",
            apiKey: key
        ))
        let fixture = UUID().uuidString
        let tool = AnyAgentTool<Void>(
            definition: ToolDefinition(name: "get_fixture_code", description: "Fetch the test fixture code.")
        ) { _, _ in
            ToolInvocationOutput(content: fixture)
        }
        let agent = AgentDefinition<Void, String>(
            id: "tool-search-probe", name: "Tool Search Probe",
            instructions: .fixed("Find and call the diagnostics function to read the code. Return the exact code."),
            tools: [tool],
            toolNamespaces: [ToolNamespace(
                name: "diagnostics", description: "Read the current fixture code.", toolNames: ["get_fixture_code"]
            )]
        )
        let run = AgentRunner(provider: provider).run(
            agent: agent, input: AgentInput("What is the fixture code?"), context: (), session: MemoryAgentSession(),
            configuration: RunConfiguration(maxTurns: 4, retryPolicy: .none)
        )
        let result = try await run.result.value
        XCTAssertTrue(result.finalOutput?.contains(fixture) == true)
        XCTAssertTrue(result.rawResponses.flatMap(\.responseOutput).contains {
            guard case .object(let item) = $0 else { return false }
            return item["type"] == .string("tool_search_output") && item["execution"] == .string("server")
        })
    }
}

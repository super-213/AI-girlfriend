import Foundation

struct OpenAIResponsesStreamParser: AgentStreamParser {
    private var text = ""
    private var responseID: String?
    private var completed = false

    mutating func consume(line: String) throws -> [ModelStreamEvent] {
        guard let json = try AgentProviderWireSupport.jsonObject(
            from: line, detectHostedSearchRejection: true
        ) else { return [] }
        if json["__done"] as? Bool == true {
            guard completed else {
                throw ModelProviderError.invalidResponse("Responses 流在 response.completed 前中断")
            }
            return []
        }
        let type = json["type"] as? String
        if type == "response.output_text.delta",
           let delta = json["delta"] as? String,
           !delta.isEmpty {
            text += delta
            return [.textDelta(delta)]
        }
        if type == "response.failed" || type == "response.incomplete" {
            let response = json["response"] as? [String: Any]
            let detailValue = response?["error"] ?? response?["incomplete_details"]
            let detail = detailValue.map { AgentProviderWireSupport.diagnosticDescription($0) }
                ?? "Responses 请求未完成"
            if type == "response.failed",
               AgentProviderWireSupport.rejectsHostedToolSearch(response?["error"] as? [String: Any]) {
                throw ModelProviderError.hostedToolSearchUnsupported(detail)
            }
            throw ModelProviderError.invalidResponse(detail)
        }
        guard type == "response.completed",
              let response = json["response"] as? [String: Any] else { return [] }
        completed = true
        responseID = response["id"] as? String
        let parsed = try Self.response(response, fallbackText: text)
        text = parsed.content
        return [.completed(parsed)]
    }

    mutating func finish() throws -> [ModelStreamEvent] {
        guard completed else {
            throw ModelProviderError.invalidResponse("Responses 流在 response.completed 前中断")
        }
        return []
    }

    static func response(_ response: [String: Any], fallbackText: String = "") throws -> ModelResponse {
        var outputText = ""
        var calls: [ToolCallItem] = []
        let output = response["output"] as? [[String: Any]] ?? []
        let replayableOutput = try output.map(JSONValue.init(any:))
        for item in output {
            switch item["type"] as? String {
            case "message":
                for content in item["content"] as? [[String: Any]] ?? []
                where content["type"] as? String == "output_text" {
                    outputText += content["text"] as? String ?? ""
                }
            case "function_call":
                guard let name = item["name"] as? String else { continue }
                let namespace = item["namespace"] as? String
                calls.append(ToolCallItem(
                    id: item["call_id"] as? String
                        ?? item["id"] as? String
                        ?? "call-\(UUID().uuidString)",
                    name: name,
                    arguments: item["arguments"] as? String ?? "{}",
                    namespace: namespace == "" ? nil : namespace
                ))
            default:
                continue
            }
        }
        return ModelResponse(
            id: response["id"] as? String,
            content: outputText.isEmpty ? fallbackText : outputText,
            toolCalls: calls,
            usage: AgentProviderWireSupport.usage(response["usage"] as? [String: Any]),
            responseOutput: replayableOutput
        )
    }
}

struct OpenAIResponsesProviderCodec: AgentProviderCodec {
    let id = "openai-responses"
    let capabilities = ModelCapabilities(
        supportsTools: true,
        supportsParallelTools: true,
        supportsStructuredOutput: true,
        supportsImageInput: true,
        supportsServerManagedState: true,
        supportsPromptCaching: true,
        supportsResponsesAPI: true
    )

    func makeRequest(
        _ request: ModelRequest,
        configuration: AgentProviderConfiguration
    ) throws -> URLRequest {
        var instructions: [String] = []
        var input: [[String: Any]] = []
        var replayingModelOutput = false
        let usesHostedSearch = !request.deferredToolNamespaces.isEmpty
        var namespacesByCallID: [String: String] = [:]
        for item in request.items {
            switch item {
            case .message(let message):
                if message.role == .system {
                    if let content = message.content { instructions.append(content) }
                    continue
                }
                if message.role == .assistant && replayingModelOutput { continue }
                if message.role == .user { replayingModelOutput = false }
                var content: [[String: Any]] = []
                if let text = message.content, !text.isEmpty {
                    content.append([
                        "type": message.role == .assistant ? "output_text" : "input_text",
                        "text": text
                    ])
                }
                if message.role == .user {
                    content.append(contentsOf: message.imagePaths.map {
                        ["type": "input_image", "image_url": Self.imageDataURL(path: $0)]
                    })
                }
                input.append([
                    "type": "message",
                    "role": message.role.rawValue,
                    "content": content
                ])
            case .responseOutput(let output):
                input.append(contentsOf: try output.compactMap { item in
                    guard var object = item.foundationValue as? [String: Any] else {
                        throw ModelProviderError.invalidResponse("Responses 历史输出项不是 JSON 对象")
                    }
                    if !usesHostedSearch {
                        switch object["type"] as? String {
                        case "tool_search_call", "tool_search_output": return nil
                        case "function_call": object.removeValue(forKey: "namespace")
                        default: break
                        }
                    }
                    return object
                })
                replayingModelOutput = true
            case .toolCall(let call):
                let namespace = usesHostedSearch ? call.namespace : nil
                namespacesByCallID[call.id] = namespace
                if replayingModelOutput { continue }
                var functionCall = [
                    "type": "function_call",
                    "call_id": call.id,
                    "name": call.name,
                    "arguments": call.arguments
                ]
                functionCall["namespace"] = namespace
                input.append(functionCall)
            case .toolResult(let result):
                var functionResult = [
                    "type": "function_call_output",
                    "call_id": result.toolCallID,
                    "output": result.content
                ]
                functionResult["namespace"] = namespacesByCallID.removeValue(forKey: result.toolCallID)
                input.append(functionResult)
                replayingModelOutput = false
            case .compaction(let compaction):
                input.append([
                    "type": "message",
                    "role": "developer",
                    "content": [["type": "input_text", "text": compaction.summary]]
                ])
            case .handoff, .guardrail, .approval:
                continue
            }
        }

        var payload: [String: Any] = [
            "model": AgentProviderWireSupport.modelID(request, fallback: configuration.model),
            "input": input,
            "stream": true,
            "parallel_tool_calls": !usesHostedSearch,
            "store": false
        ]
        if !instructions.isEmpty { payload["instructions"] = instructions.joined(separator: "\n\n") }
        if !request.tools.isEmpty || usesHostedSearch {
            payload["tools"] = try wireTools(for: request)
            payload["tool_choice"] = "auto"
        }
        if let output = request.outputSchema {
            var format: [String: Any] = [
                "type": "json_schema",
                "name": output.name,
                "schema": output.schema.foundationValue,
                "strict": output.strict
            ]
            if let description = output.description { format["description"] = description }
            payload["text"] = ["format": format]
        }
        return try AgentProviderWireSupport.request(
            endpoint: configuration.endpoint,
            apiKey: configuration.apiKey,
            payload: payload
        )
    }

    func makeParser() -> any AgentStreamParser { OpenAIResponsesStreamParser() }

    private func wireTools(for request: ModelRequest) throws -> [[String: Any]] {
        let namespaces = request.deferredToolNamespaces
        guard !namespaces.isEmpty else {
            return request.tools.map(AgentProviderWireSupport.strictToolJSON)
        }
        try ToolNamespace.validate(namespaces, toolNames: request.tools.map(\.name), reservedNames: [])
        let definitions = Dictionary(uniqueKeysWithValues: request.tools.map { ($0.name, $0) })
        let deferredNames = Set(namespaces.flatMap(\.toolNames))
        var tools = request.tools.filter { !deferredNames.contains($0.name) }
            .map(AgentProviderWireSupport.strictToolJSON)
        tools += namespaces.map { namespace in
            [
                "type": "namespace",
                "name": namespace.name,
                "description": namespace.description,
                "tools": namespace.toolNames.compactMap { name -> [String: Any]? in
                    guard let definition = definitions[name] else { return nil }
                    var function = AgentProviderWireSupport.strictToolJSON(definition)
                    function["defer_loading"] = true
                    return function
                }
            ]
        }
        tools.append(["type": "tool_search"])
        return tools
    }

    private static func imageDataURL(path: String) -> String {
        let attachment = AgentImageAttachment(path: path)
        guard let base64 = attachment.base64Payload() else { return "" }
        return "data:\(attachment.mimeType);base64,\(base64)"
    }
}

public struct OpenAIResponsesProvider: AgentModelProvider {
    private let base: HTTPAgentModelProvider
    private let configuration: AgentProviderConfiguration
    private let hostedToolSearch: Bool?
    public var id: String { base.id }
    public var capabilities: ModelCapabilities { base.capabilities }

    public init(
        configuration: AgentProviderConfiguration,
        transport: any AgentHTTPTransport = URLSessionAgentHTTPTransport.shared,
        hostedToolSearch: Bool? = nil
    ) {
        self.configuration = configuration
        self.hostedToolSearch = hostedToolSearch
        base = HTTPAgentModelProvider(
            configuration: configuration,
            codec: OpenAIResponsesProviderCodec(),
            transport: transport
        )
    }

    public func supportsHostedToolSearch(for model: AgentModelConfiguration) -> Bool {
        if let hostedToolSearch { return hostedToolSearch }
        guard configuration.endpoint.host?.lowercased() == "api.openai.com" else { return false }
        let modelID = model.modelID == "default" ? configuration.model : model.modelID
        guard modelID.hasPrefix("gpt-"),
              let version = modelID.dropFirst(4).split(separator: "-").first else { return false }
        let components = version.split(separator: ".", omittingEmptySubsequences: false)
        guard (1...2).contains(components.count),
              let major = Int(components[0]),
              let minor = components.count == 2 ? Int(components[1]) : 0 else { return false }
        guard !modelID.hasPrefix("gpt-5.4-nano") else { return false }
        return major > 5 || (major == 5 && minor >= 4)
    }

    public func streamResponse(request: ModelRequest) -> AsyncThrowingStream<ModelStreamEvent, Error> {
        base.streamResponse(request: request)
    }
    public func cancel(runID: UUID) async { await base.cancel(runID: runID) }
}

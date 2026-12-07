import Foundation

/// A named group of registered function tools whose definitions are loaded together
/// on providers that use the built-in discovery function.
public struct ToolNamespace: Equatable, Sendable {
    public let name: String
    public let description: String
    public let toolNames: [String]

    public init(name: String, description: String, toolNames: [String]) {
        self.name = name
        self.description = description
        self.toolNames = toolNames
    }

    static func validate(
        _ namespaces: [Self],
        toolNames: [String],
        reservedNames: [String]
    ) throws {
        guard !namespaces.isEmpty else { return }
        let tools = Set(toolNames)
        let reserved = Set(reservedNames + [ToolExposure.discoveryName, "tool_search"])
        guard tools.count == toolNames.count, tools.isDisjoint(with: reserved) else {
            throw AgentError.invalidConfiguration("配置工具命名空间时，工具名称必须唯一且不能使用保留名称")
        }
        var namespaceNames = Set<String>()
        var groupedTools = Set<String>()
        for namespace in namespaces {
            guard namespace.name.range(of: "^[a-zA-Z0-9_-]{1,64}$", options: .regularExpression) != nil,
                  !namespace.description.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  !namespace.toolNames.isEmpty,
                  !tools.contains(namespace.name),
                  !reserved.contains(namespace.name),
                  namespaceNames.insert(namespace.name).inserted else {
                throw AgentError.invalidConfiguration("无效或重复的工具命名空间：\(namespace.name)")
            }
            for name in namespace.toolNames {
                guard tools.contains(name), groupedTools.insert(name).inserted else {
                    throw AgentError.invalidConfiguration("工具未注册或重复分组：\(name)")
                }
            }
        }
    }
}

struct ToolExposure {
    static let discoveryName = "discover_tools"

    let namespaces: [ToolNamespace]
    private(set) var usesHostedSearch: Bool
    private(set) var hostedSearchRejected: Bool
    let initiallyAvailableToolNames: Set<String>
    private let namespaceByTool: [String: String]
    private(set) var loadedToolNames: Set<String>

    init(
        namespaces: [ToolNamespace],
        supportsHostedSearch: Bool,
        loadedToolNames: Set<String> = [],
        initiallyAvailableToolNames: Set<String> = [],
        hostedSearchRejected: Bool = false
    ) {
        self.initiallyAvailableToolNames = initiallyAvailableToolNames.intersection(namespaces.flatMap(\.toolNames))
        self.namespaces = namespaces.compactMap { namespace in
            let deferred = namespace.toolNames.filter { !initiallyAvailableToolNames.contains($0) }
            guard !deferred.isEmpty else { return nil }
            return ToolNamespace(name: namespace.name, description: namespace.description, toolNames: deferred)
        }
        self.hostedSearchRejected = hostedSearchRejected
        usesHostedSearch = supportsHostedSearch && !hostedSearchRejected && !self.namespaces.isEmpty
        namespaceByTool = Dictionary(uniqueKeysWithValues: self.namespaces.flatMap { namespace in
            namespace.toolNames.map { ($0, namespace.name) }
        })
        self.loadedToolNames = loadedToolNames.intersection(namespaceByTool.keys)
    }

    var hostedNamespaces: [ToolNamespace] { usesHostedSearch ? namespaces : [] }
    var hasLocalDiscovery: Bool { !namespaces.isEmpty && !usesHostedSearch }
    var mode: ToolLoadingMode {
        if usesHostedSearch { return .hosted }
        return hasLocalDiscovery ? .local : .eager
    }

    mutating func useLocalDiscoveryAfterRejection() {
        usesHostedSearch = false
        hostedSearchRejected = true
    }

    var discoveryDefinition: ToolDefinition? {
        guard hasLocalDiscovery else { return nil }
        let catalog = namespaces.map { "\($0.name): \($0.description)" }.joined(separator: "\n")
        return ToolDefinition(
            name: Self.discoveryName,
            description: """
            用 namespaces 一次选择完成任务需要的工具组。下一轮会提供所选工具的函数和参数。
            \(catalog)
            """,
            parameters: .object([
                "type": .string("object"),
                "properties": .object([
                    "namespaces": .object([
                        "type": .string("array"),
                        "minItems": .number(1),
                        "items": .object([
                            "type": .string("string"),
                            "enum": .array(namespaces.map { .string($0.name) })
                        ])
                    ])
                ]),
                "required": .array([.string("namespaces")]),
                "additionalProperties": .bool(false)
            ])
        )
    }

    func requestDefinitions(_ definitions: [ToolDefinition]) -> [ToolDefinition] {
        if usesHostedSearch { return definitions }
        return definitions.filter { isLoaded($0.name) } + [discoveryDefinition].compactMap { $0 }
    }

    func budgetDefinitions(_ definitions: [ToolDefinition]) -> [ToolDefinition] {
        guard usesHostedSearch else { return requestDefinitions(definitions) }
        return definitions.filter { isLoaded($0.name) }
            + namespaces.map { ToolDefinition(name: $0.name, description: $0.description) }
            + [ToolDefinition(name: "tool_search", description: "")]
    }

    func permits(_ call: ToolCallItem) -> Bool {
        guard isLoaded(call.name) else { return false }
        return call.namespace == (usesHostedSearch ? namespaceByTool[call.name] : nil)
    }

    private func isLoaded(_ name: String) -> Bool {
        namespaceByTool[name] == nil || loadedToolNames.contains(name)
    }

    mutating func discover(_ call: ToolCallItem) -> ToolResultItem {
        guard hasLocalDiscovery else {
            return discoveryError(call, AgentError.toolUnavailable(call.name).localizedDescription)
        }
        do {
            guard let arguments = try JSONSerialization.jsonObject(with: Data(call.arguments.utf8)) as? [String: Any],
                  arguments.count == 1 else {
                return discoveryError(call, "请传入一个 namespaces 字符串数组。")
            }
            // Older model histories can still contain the singular argument.
            let selectedNames = Set(
                (arguments["namespaces"] as? [String]) ?? [arguments["namespace"] as? String].compactMap { $0 }
            )
            guard !selectedNames.isEmpty else {
                return discoveryError(call, "namespaces 至少要包含一个工具组。")
            }
            let unknown = selectedNames.subtracting(namespaces.map(\.name))
            guard unknown.isEmpty else {
                return discoveryError(call, "未知工具组：\(unknown.sorted().joined(separator: ", "))")
            }
            let selected = namespaces.filter { selectedNames.contains($0.name) }
            let tools = selected.flatMap(\.toolNames)
            loadedToolNames.formUnion(tools)
            return ToolResultItem(
                toolCallID: call.id,
                toolName: call.name,
                content: "已加载工具组 \(selected.map(\.name).joined(separator: ", "))。下一轮可调用：\(tools.joined(separator: ", "))。",
                isError: false
            )
        } catch {
            return discoveryError(call, error.localizedDescription)
        }
    }

    private func discoveryError(_ call: ToolCallItem, _ detail: String) -> ToolResultItem {
        ToolResultItem(toolCallID: call.id, toolName: call.name, content: detail, isError: true)
    }

    mutating func restoreHostedTools(from items: [AgentItem]) {
        guard usesHostedSearch else { return }
        loadedToolNames.removeAll()
        for item in items {
            switch item {
            case .handoff: loadedToolNames.removeAll()
            case .responseOutput(let output): recordHostedOutput(output)
            default: break
            }
        }
    }

    mutating func recordHostedOutput(_ output: [JSONValue]) {
        guard usesHostedSearch else { return }
        for case .object(let item) in output
        where item["type"] == .string("tool_search_output")
            && item["execution"] == .string("server") && item["status"] == .string("completed") {
            guard case .array(let tools) = item["tools"] else { continue }
            for case .object(let group) in tools where group["type"] == .string("namespace") {
                guard case .string(let name) = group["name"],
                      case .array(let functions) = group["tools"] else { continue }
                for case .object(let function) in functions where function["type"] == .string("function") {
                    guard case .string(let toolName) = function["name"],
                          namespaceByTool[toolName] == name else { continue }
                    loadedToolNames.insert(toolName)
                }
            }
        }
    }
}

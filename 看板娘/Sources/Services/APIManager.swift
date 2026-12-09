//
//  APIManager.swift
//  看板娘
//
//  Model configuration, context-window lookup, and system prompt construction.
//

import Foundation
import SwiftUI

@MainActor
final class APIManager {
    // MARK: - 配置存储

    /// 系统提示词
    @AppStorage("systemPrompt") private var systemPrompt = "你的名字叫布偶熊·觅语，用80%可爱和20%傲娇的风格回答问题，在回答问题前都要说：指挥官，你好。"

    private let defaults: UserDefaults
    private let keyStore: any APIKeyStoring
    private let transport: any AgentHTTPTransport
    private static var contextWindowTokenCache: [String: Int] = [:]

    init(
        defaults: UserDefaults = .standard,
        keyStore: any APIKeyStoring = KeychainAPIKeyStore.shared,
        transport: any AgentHTTPTransport = URLSessionAgentHTTPTransport.shared
    ) {
        self.defaults = defaults
        self.keyStore = keyStore
        self.transport = transport
    }

    // MARK: - 外部接口

    var contextWindowConfigurationIdentifier: String {
        ModelConfigurationLibrary.storedMetadata(from: defaults)?.activeConfiguration?.connectionIdentifier
            ?? legacyModelConfiguration.legacyConnectionIdentifier
    }

    func resolveContextWindowTokenCount(
        for configuration: ModelConfiguration,
        completion: @escaping @MainActor @Sendable (Int?) -> Void
    ) {
        let cacheKey = configuration.connectionIdentifier
        if let cached = Self.contextWindowTokenCache[cacheKey] {
            completion(cached)
            return
        }

        let model = configuration.aiModel
        guard configuration.provider.caseInsensitiveCompare(ModelProvider.openAICompatible.rawValue) == .orderedSame,
              let url = Self.qwenModelCatalogURL(chatCompletionsURL: configuration.apiUrl, model: model),
              !configuration.apiKey.isEmpty else {
            completion(nil)
            return
        }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = 5
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(configuration.apiKey)", forHTTPHeaderField: "Authorization")

        URLSession.shared.dataTask(with: request) { data, response, _ in
            let statusCode = (response as? HTTPURLResponse)?.statusCode
            let tokenCount = data.flatMap {
                Self.qwenContextWindowTokenCount(responseData: $0, model: model)
            }
            Task { @MainActor in
                let resolved = statusCode.map({ 200..<300 ~= $0 }) == true ? tokenCount : nil
                if let resolved {
                    Self.contextWindowTokenCache[cacheKey] = resolved
                }
                completion(resolved)
            }
        }.resume()
    }

    nonisolated static func qwenModelCatalogURL(
        chatCompletionsURL: String,
        model: String
    ) -> URL? {
        guard !model.isEmpty,
              let endpoint = OpenAICompatibleURL.chatEndpoint(from: chatCompletionsURL),
              var components = URLComponents(url: endpoint, resolvingAgainstBaseURL: false),
              components.scheme?.lowercased() == "https",
              components.host != nil,
              components.path.lowercased().hasSuffix("/compatible-mode/v1/chat/completions") else {
            return nil
        }

        components.path = "/api/v1/models"
        components.queryItems = [
            URLQueryItem(name: "model", value: model),
            URLQueryItem(name: "page_no", value: "1"),
            URLQueryItem(name: "page_size", value: "20")
        ]
        return components.url
    }

    nonisolated static func qwenContextWindowTokenCount(
        responseData: Data,
        model: String
    ) -> Int? {
        guard let json = try? JSONSerialization.jsonObject(with: responseData) as? [String: Any],
              let output = json["output"] as? [String: Any],
              let models = output["models"] as? [[String: Any]],
              let matched = models.first(where: {
                  ($0["model"] as? String)?.caseInsensitiveCompare(model) == .orderedSame
              }),
              let modelInfo = matched["model_info"] as? [String: Any] else {
            return nil
        }

        let value = modelInfo["context_window"]
        let tokenCount: Int?
        switch value {
        case let number as NSNumber:
            tokenCount = number.intValue
        case let string as String:
            tokenCount = Int(string)
        default:
            tokenCount = nil
        }
        guard let tokenCount, tokenCount > 0 else { return nil }
        return tokenCount
    }
    
    func makeAgentModelProvider(for profile: ModelConfiguration) -> any AgentModelProvider {
        let kind = ModelProvider(rawValue: profile.provider.lowercased()) ?? .openAICompatible
        let endpoint = (kind == .openAICompatible
            ? OpenAICompatibleURL.agentEndpoint(from: profile.apiUrl, model: profile.aiModel, format: profile.apiFormat)
            : URL(string: profile.apiUrl))
            ?? URL(string: "http://127.0.0.1/invalid")!
        let configuration = AgentProviderConfiguration(
            id: profile.connectionIdentifier,
            endpoint: endpoint,
            model: profile.aiModel,
            apiKey: kind == .ollama || profile.apiKey.isEmpty ? nil : profile.apiKey
        )
        switch kind {
        case .zhipu:
            return ZhipuChatProvider(configuration: configuration, transport: transport)
        case .ollama:
            return OllamaChatProvider(configuration: configuration, transport: transport)
        case .openAICompatible:
            if endpoint.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
                .split(separator: "/").last?.lowercased() == "responses" {
                return OpenAIResponsesProvider(configuration: configuration, transport: transport)
            }
            return OpenAICompatibleChatProvider(configuration: configuration, transport: transport)
        }
    }

    func modelConfiguration(matching identifier: String? = nil) throws -> ModelConfiguration? {
        let library: ModelConfigurationLibrary
        if let stored = ModelConfigurationLibrary.storedMetadata(from: defaults),
           defaults.string(forKey: "apiKey") == nil,
           stored.configurations.allSatisfy({ $0.apiKey.isEmpty }) {
            library = stored
        } else {
            library = try ModelConfigurationLibrary.load(
                from: defaults,
                legacyConfiguration: legacyModelConfiguration,
                keyStore: keyStore
            )
        }
        let selected: ModelConfiguration?
        if let identifier {
            let exact = library.configurations.first { $0.connectionIdentifier == identifier }
            let legacyMatches = library.configurations.filter { $0.legacyConnectionIdentifier == identifier }
            selected = exact ?? (legacyMatches.count == 1 ? legacyMatches.first : nil)
        } else {
            selected = library.activeConfiguration
        }
        guard var profile = selected else { return nil }
        if profile.providerKind != .ollama, profile.apiKey.isEmpty {
            profile.apiKey = try keyStore.apiKey(for: profile.id) ?? ""
        }
        return profile.normalized()
    }

    private var legacyModelConfiguration: ModelConfiguration {
        ModelConfiguration.migratedLegacy(
            provider: defaults.string(forKey: "provider") ?? "zhipu",
            aiModel: defaults.string(forKey: "aiModel") ?? "glm-4v-flash",
            apiUrl: defaults.string(forKey: "apiUrl") ?? "https://open.bigmodel.cn/api/paas/v4/chat/completions",
            apiKey: defaults.string(forKey: "apiKey") ?? ""
        )
    }

    // MARK: - Agent/Skill 注入
    
    private func buildAugmentedSystemPrompt(basePrompt: String? = nil) -> String {
        let resolvedPrompt = basePrompt ?? systemPrompt
        var attachments: [String] = ["""
        ## 桌面 Agent 行为约定
        - 根据用户的自然语言意图选择工具，不要仅靠关键词匹配。
        - 查找文件后优先返回 search_files 结果，让用户在原生结果卡片中选择。
        - 用户添加的图片会作为真实多模态输入；直接观察图像，需要文字细节时再使用 read_document OCR。
        - 修改多个文件或操作外部应用前，先调用 present_action_plan；文本覆盖的差异会由确认界面展示。
        - 需要产出 Office/PDF 文件时使用 write_document；用户要求反悔时使用 undo_last_file_operation。
        - 优先使用 open_application、Shortcuts 和结构化工具；仅在必要时使用 AppleScript/辅助功能。
        - 没有专用工具时，使用 observe_desktop 观察界面，再用 perform_ui_action 执行单步操作；优先按 element_handle 或控件名称定位，仅在无法语义定位时使用坐标。
        - 每次界面操作后根据新的截图和 Accessibility 状态验证结果；不要把事件已发出当成任务已完成。
        - 调用 perform_ui_action 时尽量提供 expected_text、expected_element、expected_element_absent 或 expected_window_title；客户端会轮询界面直到满足条件或超时。
        - 多个控件同名时不要猜测：优先用 element_handle，或提供 scope_handle、window_handle、row_label、role 或 occurrence。表格行、树节点、列表项和弹窗都要保留所属作用域。
        - AX 树信息不足时使用 observe_desktop 返回的 OCR visual_handle。仅使用原始坐标时必须同时传入 coordinate_observation_id；如果客户端拒绝过期坐标，必须根据新观察重新定位。
        - 需要悬停、按住/释放、精确分段滚动、剪贴板粘贴、层级菜单、文件选择/保存面板或跨应用文件传递时，直接使用 perform_ui_action 的对应 action；发送文件优先 paste_files，只有目标必须接受拖放时才用 drag_files。
        - 验证失败后客户端会先重新激活应用并强制 AX+OCR 观察；仅 set_value、mouse_move、hover 和 mouse_up 可安全自动重放一次。不要要求客户端重放点击、输入、粘贴、保存、菜单、文件选择或文件发送。
        - 如果高风险操作已发出但验证失败，先重新观察并说明不确定性，不要自动重复发送、删除、付款、覆盖或提交动作。
        """]
        
        if let agentContent = loadAgentContent() {
            attachments.append("## agent.md\n\(agentContent)")
        }
        
        if let catalog = loadSkillCatalog() {
            attachments.append(catalog)
        }
        
        guard !attachments.isEmpty else {
            return resolvedPrompt
        }
        
        let appendix = "\n\n工具/技能说明段:\n" + attachments.joined(separator: "\n\n")
        return resolvedPrompt + appendix
    }
    
    func systemPromptContent(basePrompt: String? = nil) -> String {
        buildAugmentedSystemPrompt(basePrompt: basePrompt)
    }
    
    private func loadAgentContent() -> String? {
        guard let data = UserDefaults.standard.data(forKey: AgentSkillStorageKeys.agentFile),
              let saved = try? JSONDecoder().decode(AgentFile.self, from: data) else {
            return nil
        }
        
        let url = URL(fileURLWithPath: saved.path)
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        return try? String(contentsOf: url, encoding: .utf8)
    }
    
    private func loadSkillCatalog() -> String? {
        var catalog = SkillLibrary.enabledCatalog()
        if KnowledgeBaseRegistry.shared.hasEnabledKnowledgeBase {
            catalog.append([
                "name": KnowledgeBaseAnswerSkill.name,
                "description": KnowledgeBaseAnswerSkill.description
            ])
        }
        guard !catalog.isEmpty,
              let data = try? JSONSerialization.data(withJSONObject: catalog, options: [.sortedKeys]),
              let json = String(data: data, encoding: .utf8) else {
            return nil
        }
        return """
        ## 可用 Skills
        \(json)

        根据 name 和 description 判断用户任务是否匹配某项 Skill。
        匹配时必须先调用 read_skill 读取完整指令，再按指令继续处理。
        Skills 目录中的 name 不是可调用工具名，禁止直接调用名为 weather 等 Skill name 的函数。
        Skill 是工作流指令，不代表客户端必然提供了其中提到的执行能力。
        """
    }

}

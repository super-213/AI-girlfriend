import Foundation
import Testing
@testable import 看板娘

private final class ModelCatalogURLProtocol: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url else { return }
        let body: String
        let status: Int
        switch url.path {
        case "/compatible-mode/v1/models":
            status = 404
            body = "{}"
        case "/api/v1/models":
            status = request.value(forHTTPHeaderField: "Authorization") == "Bearer test-key" ? 200 : 401
            body = #"{"output":{"models":[{"model":"qwen-plus"},{"model":"qwen-max"}]}}"#
        case "/v1/models":
            if url.port == 11434 {
                status = 404
                body = "{}"
            } else {
                status = 200
                body = #"{"object":"list","data":[{"id":"model-b"},{"id":"model-a"},{"id":"model-a"}]}"#
            }
        case "/api/tags":
            status = 200
            body = #"{"models":[{"name":"llama3:latest"},{"name":"qwen2.5:latest"}]}"#
        default:
            status = 200
            body = #"{"object":"list","data":[{"id":"model-b"},{"id":"model-a"},{"id":"model-a"}]}"#
        }
        let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

struct ModelCatalogServiceTests {
    private func configuration(_ provider: ModelProvider, url: String, key: String = "") -> ModelConfiguration {
        ModelConfiguration(name: "Test", provider: provider.rawValue, aiModel: "", apiUrl: url, apiKey: key)
    }

    private func service() -> ModelCatalogService {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [ModelCatalogURLProtocol.self]
        return ModelCatalogService(session: URLSession(configuration: configuration))
    }

    @Test
    func compatibleURLAcceptsBaseAndCompleteChatEndpoint() {
        let base = "https://example.com/proxy/v1"
        let complete = base + "/chat/completions"
        #expect(OpenAICompatibleURL.chatEndpoint(from: base)?.absoluteString == complete)
        #expect(OpenAICompatibleURL.chatEndpoint(from: base + "/")?.absoluteString == complete)
        #expect(OpenAICompatibleURL.chatEndpoint(from: complete)?.absoluteString == complete)
        #expect(OpenAICompatibleURL.baseURLString(from: complete) == base)
        #expect(OpenAICompatibleURL.baseURLString(from: complete + "/") == base)
        #expect(OpenAICompatibleURL.chatEndpoint(from: base + "/responses")?.absoluteString == base + "/responses")
        #expect(OpenAICompatibleURL.chatEndpoint(from: "invalid") == nil)
    }

    @Test
    func gpt62SolUsesResponsesOnlyForTheOfficialOpenAIEndpoint() {
        let base = "https://api.openai.com/v1"
        let chat = base + "/chat/completions"
        let responses = base + "/responses"
        let compatibleBase = "https://example.com/proxy/v1"
        #expect(OpenAICompatibleURL.agentEndpoint(from: base, model: "gpt-6.2-sol")?.absoluteString == responses)
        #expect(OpenAICompatibleURL.agentEndpoint(from: chat, model: "gpt-6.2-sol")?.absoluteString == responses)
        #expect(OpenAICompatibleURL.agentEndpoint(from: responses, model: "gpt-6.2-sol")?.absoluteString == responses)
        #expect(OpenAICompatibleURL.agentEndpoint(from: base, model: "gpt-4.1-mini")?.absoluteString == chat)
        #expect(OpenAICompatibleURL.agentEndpoint(from: compatibleBase, model: "gpt-6.2-sol")?.absoluteString
            == compatibleBase + "/chat/completions")
    }

    @Test
    func explicitAPIFormatRoundTripsAndRoutesCompatibleServices() throws {
        let base = "https://example.test/proxy/team%2Fchat/v1"
        let chat = base + "/chat/completions"
        let responses = base + "/responses"
        var profile = configuration(.openAICompatible, url: base)
        profile.aiModel = "compatible-model"
        let previousData = try JSONEncoder().encode(profile)
        let previous = try JSONDecoder().decode(ModelConfiguration.self, from: previousData)
        #expect(previous.apiFormat == .automatic)

        profile.apiFormat = .responses
        let restored = try JSONDecoder().decode(ModelConfiguration.self, from: JSONEncoder().encode(profile))
        #expect(restored == profile)
        #expect(restored.connectionIdentifier != previous.connectionIdentifier)
        #expect(OpenAICompatibleURL.agentEndpoint(from: base, model: profile.aiModel, format: restored.apiFormat)?
            .absoluteString == responses)
        #expect(OpenAICompatibleURL.agentEndpoint(from: chat, model: profile.aiModel, format: .responses)?
            .absoluteString == responses)
        #expect(OpenAICompatibleURL.agentEndpoint(from: responses, model: profile.aiModel, format: .chatCompletions)?
            .absoluteString == chat)
    }

    @Test
    func standardModelsURLKeepsVersionPrefix() async throws {
        let config = configuration(.openAICompatible, url: "http://localhost:1234/v1/chat/completions")
        #expect(ModelCatalogService.catalogURLs(for: config).first?.absoluteString == "http://localhost:1234/v1/models")
        let baseConfig = configuration(.openAICompatible, url: "http://localhost:1234/v1/")
        #expect(ModelCatalogService.catalogURLs(for: baseConfig).first?.absoluteString == "http://localhost:1234/v1/models")
        #expect(try await service().models(for: baseConfig) == ["model-a", "model-b"])
        #expect(try await service().models(for: config) == ["model-a", "model-b"])
    }

    @Test
    func dashScopeFallsBackToNativeCatalog() async throws {
        let config = configuration(.openAICompatible, url: "https://dashscope.aliyuncs.com/compatible-mode/v1/chat/completions", key: "test-key")
        #expect(try await service().models(for: config) == ["qwen-max", "qwen-plus"])
    }

    @Test
    func invalidKeyReportsAuthenticationFailure() async {
        let config = configuration(
            .openAICompatible,
            url: "https://dashscope.aliyuncs.com/compatible-mode/v1",
            key: "wrong-key"
        )
        await #expect(throws: ModelCatalogService.CatalogError.unauthorized) {
            try await service().models(for: config)
        }
    }

    @Test
    func workspaceDomainFallsBackToNativeCatalog() async throws {
        let config = configuration(
            .openAICompatible,
            url: "https://llm-example.cn-beijing.maas.aliyuncs.com/compatible-mode/v1/chat/completions",
            key: "test-key"
        )
        #expect(ModelCatalogService.catalogURLs(for: config).last?.path == "/api/v1/models")
        #expect(try await service().models(for: config) == ["qwen-max", "qwen-plus"])
    }

    @Test
    func ollamaFallsBackToTags() async throws {
        let config = configuration(.ollama, url: "http://localhost:11434/api/chat")
        #expect(ModelCatalogService.catalogURLs(for: config).first?.path == "/v1/models")
        #expect(try await service().models(for: config) == ["llama3:latest", "qwen2.5:latest"])
    }
}

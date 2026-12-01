import Foundation
import XCTest
@testable import KanbanAgentSDK

final class ChatCompletionProviderTests: XCTestCase {
    func testOpenAIChatOmitsRootAnyOfAndPreservesLocalValidation() throws {
        let schemaData = Data("""
        {
          "type": "object",
          "properties": {
            "text": {"type": "string"},
            "document_path": {"type": "string"},
            "source": {"anyOf": [{"type": "string"}, {"type": "null"}]}
          },
          "anyOf": [{"required": ["text"]}, {"required": ["document_path"]}],
          "additionalProperties": false
        }
        """.utf8)
        let tool = ToolDefinition(
            name: "add_to_knowledge_base",
            description: "Index text or a document path.",
            parameters: try JSONValue(any: JSONSerialization.jsonObject(with: schemaData))
        )
        let request = ModelRequest(
            runID: UUID(),
            agentID: "contract-test",
            model: AgentModelConfiguration(),
            items: [],
            tools: [tool]
        )
        let codec = ChatCompletionProviderCodec(flavor: .openAICompatible)
        let originalParameters = try XCTUnwrap(tool.parameters.foundationValue as? [String: Any])
        var openAIParameters = originalParameters
        openAIParameters.removeValue(forKey: "anyOf")

        for (address, expectedParameters) in [
            ("https://api.openai.com/v1/chat/completions", openAIParameters),
            ("https://dashscope.aliyuncs.com/compatible-mode/v1/chat/completions", originalParameters)
        ] {
            let endpoint = try XCTUnwrap(URL(string: address))
            let urlRequest = try codec.makeRequest(
                request,
                configuration: AgentProviderConfiguration(id: address, endpoint: endpoint, model: "test-model")
            )
            let body = try XCTUnwrap(urlRequest.httpBody)
            let payload = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
            let sentTools = try XCTUnwrap(payload["tools"] as? [[String: Any]])
            let sentFunction = try XCTUnwrap(sentTools.first?["function"] as? [String: Any])
            let parameters = try XCTUnwrap(sentFunction["parameters"])
            XCTAssertEqual(try JSONValue(any: parameters), try JSONValue(any: expectedParameters), address)
        }

        XCTAssertThrowsError(try ToolArgumentValidator.validate("{}", definition: tool))
        XCTAssertNoThrow(try ToolArgumentValidator.validate(#"{"text":"notes"}"#, definition: tool))
        XCTAssertNoThrow(try ToolArgumentValidator.validate(#"{"document_path":"/tmp/notes.txt"}"#, definition: tool))
    }
}

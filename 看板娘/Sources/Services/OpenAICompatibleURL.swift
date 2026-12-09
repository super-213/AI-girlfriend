import Foundation

/// Converts a user-supplied base URL or a legacy complete endpoint into request URLs.
enum OpenAICompatibleURL {
    static func baseURLString(from address: String) -> String {
        let trimmed = address.trimmingCharacters(in: .whitespacesAndNewlines)
        guard var components = URLComponents(string: trimmed) else { return trimmed }
        let path = components.percentEncodedPath.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard let suffix = endpointSuffix(in: path) else { return trimmed }
        let basePath = String(path.dropLast(suffix.count))
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        components.percentEncodedPath = basePath.isEmpty ? "" : "/" + basePath
        return components.string ?? trimmed
    }

    static func chatEndpoint(from address: String) -> URL? {
        endpoint(from: address, defaultPath: "chat/completions")
    }

    private static func endpoint(
        from address: String,
        defaultPath: String,
        replacesExplicitPath: Bool = false
    ) -> URL? {
        let trimmed = address.trimmingCharacters(in: .whitespacesAndNewlines)
        guard var components = URLComponents(string: trimmed),
              let scheme = components.scheme?.lowercased(),
              ["http", "https"].contains(scheme),
              components.host != nil else { return nil }

        var path = components.percentEncodedPath.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        if let suffix = endpointSuffix(in: path) {
            guard replacesExplicitPath else { return components.url }
            path = String(path.dropLast(suffix.count)).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        }
        components.percentEncodedPath = "/" + (path.isEmpty ? defaultPath : path + "/" + defaultPath)
        return components.url
    }

    static func agentEndpoint(
        from address: String,
        model: String,
        format: OpenAICompatibleAPIFormat = .automatic
    ) -> URL? {
        switch format {
        case .chatCompletions:
            return endpoint(from: address, defaultPath: "chat/completions", replacesExplicitPath: true)
        case .responses:
            return endpoint(from: address, defaultPath: "responses", replacesExplicitPath: true)
        case .automatic:
            break
        }

        guard let endpoint = chatEndpoint(from: address) else { return nil }
        guard model == "gpt-6.2-sol" || model.hasPrefix("gpt-6.2-sol-"),
              endpoint.scheme?.lowercased() == "https",
              endpoint.host?.lowercased() == "api.openai.com",
              ["v1/chat/completions", "chat/completions"].contains(
                endpoint.path.trimmingCharacters(in: CharacterSet(charactersIn: "/")).lowercased()
              ),
              var components = URLComponents(url: endpoint, resolvingAgainstBaseURL: false) else {
            return endpoint
        }
        // GPT-6.2 Sol requires Responses for function calling.
        components.path = "/v1/responses"
        return components.url
    }

    private static func endpointSuffix(in path: String) -> String? {
        let path = path.lowercased()
        return ["chat/completions", "responses"].first { path == $0 || path.hasSuffix("/" + $0) }
    }
}

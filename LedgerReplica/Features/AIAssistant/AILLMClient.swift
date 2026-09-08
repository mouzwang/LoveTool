import Foundation

struct AILLMStreamResult {
    var content: String
    var toolCalls: [AIToolCall]
}

struct AILLMClient {
    let configuration: AIAssistantConfiguration

    var sanitizedKey: String {
        String(configuration.apiKey.unicodeScalars.filter { (33...126).contains($0.value) })
    }

    var endpointURL: URL? {
        var trimmed = configuration.apiBaseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        while trimmed.hasSuffix("/") {
            trimmed.removeLast()
        }
        // Accept both base URLs and full endpoint URLs.
        if trimmed.lowercased().hasSuffix("/chat/completions") {
            return URL(string: trimmed)
        }
        return URL(string: trimmed)?.appendingPathComponent("chat/completions")
    }

    func stream(
        messages: [AIAssistantMessage],
        tools: [[String: Any]],
        onDelta: @escaping (String) async -> Void
    ) async throws -> AILLMStreamResult {
        guard configuration.isConfigured else { throw AIAssistantError.notConfigured }
        guard let baseURL = endpointURL else {
            throw AIAssistantError.invalidBaseURL
        }

        var request = URLRequest(url: baseURL)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let key = sanitizedKey
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        request.timeoutInterval = 120

        var body: [String: Any] = [
            "model": configuration.modelName,
            "messages": messages.map { Self.messagePayload($0) },
            "stream": true,
            "temperature": 0.2
        ]
        if !tools.isEmpty {
            body["tools"] = tools
            body["tool_choice"] = "auto"
        }
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (bytes, response) = try await URLSession.shared.bytes(for: request)
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            let data = try await bytes.reduce(into: Data()) { $0.append($1) }
            let text = String(data: data, encoding: .utf8) ?? ""
            throw AIAssistantError.httpStatus(
                http.statusCode,
                requestURL: baseURL.absoluteString,
                authLength: key.count,
                body: String(text.prefix(500))
            )
        }

        var content = ""
        var toolCalls: [AIToolCall] = []
        let decoder = JSONDecoder()

        for try await line in bytes.lines {
            guard line.hasPrefix("data:") else { continue }
            let payload = line.dropFirst("data:".count).trimmingCharacters(in: .whitespaces)
            if payload == "[DONE]" { break }
            guard let data = payload.data(using: .utf8),
                  let chunk = try? decoder.decode(AILLMChunk.self, from: data),
                  let delta = chunk.choices.first?.delta else { continue }

            if let text = delta.content, !text.isEmpty {
                content += text
                await onDelta(text)
            }
            if let deltas = delta.toolCalls {
                for piece in deltas {
                    merge(toolDelta: piece, into: &toolCalls)
                }
            }
        }

        return AILLMStreamResult(content: content, toolCalls: toolCalls)
    }

    func testConnection() async -> String {
        guard let baseURL = endpointURL else {
            return "URL 无效：\(configuration.apiBaseURL)"
        }
        var request = URLRequest(url: baseURL)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let key = sanitizedKey
        let maskedKey = Self.masked(key)
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        request.timeoutInterval = 60
        let body: [String: Any] = [
            "model": configuration.modelName,
            "messages": [["role": "user", "content": "hi"]],
            "max_tokens": 1,
            "stream": false
        ]
        request.httpBody = try? JSONSerialization.data(withJSONObject: body)

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            let status = (response as? HTTPURLResponse)?.statusCode ?? -1
            let text = String(data: data, encoding: .utf8) ?? ""
            return """
            请求地址：\(baseURL.absoluteString)
            模型：\(configuration.modelName)
            Key（打码）：\(maskedKey)
            Key 长度（清洗后）：\(key.count)
            状态码：\(status)
            响应：\(text.prefix(400))
            """
        } catch {
            return """
            请求地址：\(baseURL.absoluteString)
            Key 长度（清洗后）：\(key.count)
            请求失败：\(error.localizedDescription)
            """
        }
    }

    private func merge(toolDelta: AILLMToolCallDelta, into toolCalls: inout [AIToolCall]) {
        let index = toolDelta.index
        if index >= toolCalls.count {
            let initial = AIToolCall(id: toolDelta.id ?? "", name: toolDelta.function?.name ?? "", argumentsJSON: "")
            toolCalls.append(initial)
        }
        let existing = toolCalls[index]
        let arguments = existing.argumentsJSON + (toolDelta.function?.arguments ?? "")
        toolCalls[index] = AIToolCall(
            id: toolDelta.id ?? existing.id,
            name: toolDelta.function?.name ?? existing.name,
            argumentsJSON: arguments
        )
    }

    private static func masked(_ key: String) -> String {
        guard key.count > 14 else { return String(repeating: "*", count: key.count) }
        return "\(key.prefix(10))...\(key.suffix(4))"
    }

    private static func messagePayload(_ message: AIAssistantMessage) -> [String: Any] {
        var payload: [String: Any] = ["role": message.role]
        if let content = message.content { payload["content"] = content }
        if let toolCalls = message.toolCalls, !toolCalls.isEmpty {
            payload["tool_calls"] = toolCalls.map { call in
                [
                    "id": call.id,
                    "type": "function",
                    "function": [
                        "name": call.name,
                        "arguments": call.argumentsJSON
                    ]
                ]
            }
        }
        if message.role == "tool", let toolCallID = message.toolCallID {
            payload["tool_call_id"] = toolCallID
        }
        return payload
    }
}

private struct AILLMChunk: Decodable {
    struct Choice: Decodable {
        struct Delta: Decodable {
            let content: String?
            let toolCalls: [AILLMToolCallDelta]?

            enum CodingKeys: String, CodingKey {
                case content
                case toolCalls = "tool_calls"
            }
        }

        let delta: Delta
    }

    let choices: [Choice]
}

private struct AILLMToolCallDelta: Decodable {
    let index: Int
    let id: String?
    let function: AILLMFunctionDelta?

    struct AILLMFunctionDelta: Decodable {
        let name: String?
        let arguments: String?
    }
}

import Foundation

/// A TypeSafe System One question. See https://docs.typesafe.ai/api
struct JevQuestion: Encodable, Sendable {
    let type: String
    let instructions: JSONValue
    let criteria: JSONValue?

    static func choice(_ instructions: JSONValue, _ options: [String: JSONValue]) -> JevQuestion {
        JevQuestion(type: "choice", instructions: instructions, criteria: .object(options))
    }

    static func noul(_ instructions: JSONValue, yes: String, no: String) -> JevQuestion {
        JevQuestion(type: "noul", instructions: instructions, criteria: ["true": .string(yes), "false": .string(no)])
    }
}

struct JevAnswer: Decodable, Sendable {
    let type: String
    let noul: Double?
    let choice: String?
    let confidence: Double?
    let probabilities: [String: Double]?
}

struct JevResponse: Decodable, Sendable {
    struct Usage: Decodable, Sendable { let input_tokens: Int?; let output_tokens: Int? }
    let model: String
    let answers: [String: JevAnswer]
    let usage: Usage?

    func noul(_ id: String) -> Double { answers[id]?.noul ?? 0 }
    func choice(_ id: String) -> (String, Double)? {
        guard let a = answers[id], let c = a.choice else { return nil }
        return (c, a.confidence ?? 0)
    }
}

enum JevError: LocalizedError {
    case missingKey
    case http(Int, String)

    var errorDescription: String? {
        switch self {
        case .missingKey: return "No Jev API key. Use … → Set Jev API key."
        case .http(let code, let body): return "Jev HTTP \(code): \(body.prefix(200))"
        }
    }
}

final class JevClient: Sendable {
    let model: String
    private let endpoint = URL(string: "https://api.typesafe.ai/v1/systemone")!
    private let session: URLSession

    init(model: String = "jev-latest") {
        self.model = model
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 4
        config.httpMaximumConnectionsPerHost = 4
        self.session = URLSession(configuration: config)
    }

    func ask(state: JSONValue, questions: [String: JevQuestion]) async throws -> JevResponse {
        guard let key = APIKeyStore.load() else { throw JevError.missingKey }
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        struct Body: Encodable { let state: JSONValue; let model: String; let questions: [String: JevQuestion] }
        request.httpBody = try JSONEncoder().encode(Body(state: state, model: model, questions: questions))

        // One quick retry on rate limiting / overload; anything slower is useless for live speech.
        for attempt in 0..<2 {
            let (data, response) = try await session.data(for: request)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            if status == 200 { return try JSONDecoder().decode(JevResponse.self, from: data) }
            if (status == 429 || status == 529) && attempt == 0 {
                try await Task.sleep(for: .milliseconds(150))
                continue
            }
            throw JevError.http(status, String(decoding: data, as: UTF8.self))
        }
        throw JevError.http(0, "unreachable")
    }
}

import Foundation

/// Optional user-configured Trakt OAuth device-code client.
/// Zero hardcoded API secrets: users bring their own free Trakt Client ID.
actor TraktClient {
    static let shared = TraktClient()
    private let baseURL = "https://api.trakt.tv"

    struct DeviceCodeResponse: Decodable, Sendable {
        let device_code: String
        let user_code: String
        let verification_url: String
        let expires_in: Int
        let interval: Int
    }

    struct TokenResponse: Decodable, Sendable {
        let access_token: String
        let refresh_token: String?
        let expires_in: Int?
    }

    func requestDeviceCode(clientId: String) async throws -> DeviceCodeResponse {
        guard let url = URL(string: "\(baseURL)/oauth/device/code") else {
            throw TraktError.invalidURL
        }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: ["client_id": clientId])
        let (data, resp) = try await URLSession.shared.data(for: req)
        guard let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            throw TraktError.httpError((resp as? HTTPURLResponse)?.statusCode ?? 0)
        }
        return try JSONDecoder().decode(DeviceCodeResponse.self, from: data)
    }

    func pollForToken(clientId: String, deviceCode: String) async throws -> TokenResponse? {
        guard let url = URL(string: "\(baseURL)/oauth/device/token") else {
            throw TraktError.invalidURL
        }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: [
            "code": deviceCode,
            "client_id": clientId
        ])
        let (data, resp) = try await URLSession.shared.data(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        if code == 400 { return nil } // Pending user authorization
        if code == 429 { return nil } // Slow down
        guard (200...299).contains(code) else {
            throw TraktError.httpError(code)
        }
        return try JSONDecoder().decode(TokenResponse.self, from: data)
    }

    func scrobble(
        action: String, // "start", "pause", "stop"
        imdbId: String,
        type: String,
        progressPct: Double,
        clientId: String,
        accessToken: String
    ) async {
        guard imdbId.hasPrefix("tt"),
              let url = URL(string: "\(baseURL)/scrobble/\(action)") else { return }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("2", forHTTPHeaderField: "trakt-api-version")
        req.setValue(clientId, forHTTPHeaderField: "trakt-api-key")
        req.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")

        let key = type == "series" ? "show" : "movie"
        let body: [String: Any] = [
            key: ["ids": ["imdb": imdbId]],
            "progress": max(0, min(progressPct, 100))
        ]
        req.httpBody = try? JSONSerialization.data(withJSONObject: body)
        _ = try? await URLSession.shared.data(for: req)
    }

    enum TraktError: LocalizedError {
        case invalidURL
        case httpError(Int)
        var errorDescription: String? {
            switch self {
            case .invalidURL: return "Invalid Trakt URL."
            case .httpError(let c): return "Trakt returned HTTP \(c)."
            }
        }
    }
}

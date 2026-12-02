import Foundation

/// `/auth/v1/token` の応答のうち使う部分
private struct Session: Decodable {
    let accessToken: String

    enum CodingKeys: String, CodingKey {
        case accessToken = "access_token"
    }
}

/// ローカル Supabase の接続先とテストユーザー（D-302・D-200）。値はこのファイルだけが持つ。
/// どれもローカル専用のデモ値で、本番では使えない。
enum LocalSupabase {
    static let url = "http://127.0.0.1:54321"
    /// 応答が無い接続先（つながらないときの表示用）
    static let unreachableURL = "http://127.0.0.1:9"
    /// Supabase CLI のローカル環境に固定の publishable key（全環境共通）。
    /// 公開されているデモ値で秘密ではないので、この 1 行だけ gitleaks の対象から外す（D-303 (ios PM)）
    static let publishableKey = "sb_publishable_ACJWlzQHlZjBrEguHvfOxg_3BJgxAaH" // gitleaks:allow
    static let mamaEmail = "test-mama@example.com"
    static let emptyFamilyEmail = "test-empty@example.com"
    static let password = "stampcruise-local"
    /// 持ち主の選択（D-306）。選択肢の表示名と、seed のパパのメール・ママの auth id（小文字）
    static let papaName = "パパ"
    static let mamaName = "ママ"
    static let papaEmail = "test-papa@example.com"
    static let papaAuthID = "40000000-0000-4000-8000-000000000001"
    static let mamaAuthID = "40000000-0000-4000-8000-000000000002"
    /// サーバーが断る違うパスワード（seed のものと別の値）
    static let wrongPassword = "stampcruise-wrong"
    static let testFamilyID = "10000000-0000-4000-8000-000000000001"

    /// アプリを起動するときの launch environment
    static func launchEnvironment(email: String, url: String = Self.url) -> [String: String] {
        [
            "STAMPCRUISE_SUPABASE_URL": url,
            "STAMPCRUISE_SUPABASE_KEY": publishableKey,
            "STAMPCRUISE_TEST_EMAIL": email,
            "STAMPCRUISE_TEST_PASSWORD": password
        ]
    }

    /// 持ち主の流れの launch environment（D-306 (b) の 8 つの変数）。
    /// adult1＝パパ・adult2＝ママ。ママのパスワードだけ差し替えられる
    static func ownerEnvironment(
        url: String = Self.url,
        mamaPassword: String = Self.password
    ) -> [String: String] {
        [
            "STAMPCRUISE_SUPABASE_URL": url,
            "STAMPCRUISE_SUPABASE_KEY": publishableKey,
            "STAMPCRUISE_ADULT1_NAME": papaName,
            "STAMPCRUISE_ADULT1_EMAIL": papaEmail,
            "STAMPCRUISE_ADULT1_PASSWORD": password,
            "STAMPCRUISE_ADULT2_NAME": mamaName,
            "STAMPCRUISE_ADULT2_EMAIL": mamaEmail,
            "STAMPCRUISE_ADULT2_PASSWORD": mamaPassword
        ]
    }

    /// アプリを通さず、ママとしてサーバーからテスト家族の「今日」（"yyyy-MM-dd"）を取る
    static func familyToday() async throws -> String {
        let session: Session = try await post(
            "/auth/v1/token?grant_type=password",
            body: ["email": mamaEmail, "password": password]
        )
        return try await post(
            "/rest/v1/rpc/family_today",
            body: ["p_family_id": testFamilyID],
            accessToken: session.accessToken
        )
    }

    private struct HTTPError: Error, CustomStringConvertible {
        let description: String
    }

    private static func post<Response: Decodable>(
        _ path: String,
        body: [String: String],
        accessToken: String? = nil
    ) async throws -> Response {
        guard let endpoint = URL(string: url + path) else {
            throw HTTPError(description: "URL を作れない: \(path)")
        }
        var request = URLRequest(url: endpoint, timeoutInterval: 15)
        request.httpMethod = "POST"
        request.setValue(publishableKey, forHTTPHeaderField: "apikey")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let accessToken {
            request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        }
        request.httpBody = try JSONEncoder().encode(body)

        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode
        guard status == 200 else {
            throw HTTPError(description: "\(path) が失敗: HTTP \(status.map(String.init) ?? "応答なし")")
        }
        return try JSONDecoder().decode(Response.self, from: data)
    }
}

import Foundation
import Security
import XCTest

/// D-306 (c): シミュレーターのアプリの中で Keychain に書けて読める（署名なしだと -34018 で失敗する）。
/// 本物のセッションの service とは別の専用名を使い、終わったら消す。
final class KeychainAvailabilityTests: XCTestCase {
    private let service = "io.github.fumiyanokesinn.stampcruise.tests.keychain-availability"

    override func tearDown() {
        SecItemDelete(baseQuery as CFDictionary)
        super.tearDown()
    }

    private var baseQuery: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: "probe"
        ]
    }

    func testKeychainWritesAndReadsInsideApp() {
        SecItemDelete(baseQuery as CFDictionary)
        let value = Data("probe-value".utf8)

        var add = baseQuery
        add[kSecValueData as String] = value
        XCTAssertEqual(SecItemAdd(add as CFDictionary, nil), errSecSuccess, "Keychain に書けない（-34018 は署名なし）")

        var read = baseQuery
        read[kSecReturnData as String] = true
        var result: CFTypeRef?
        XCTAssertEqual(SecItemCopyMatching(read as CFDictionary, &result), errSecSuccess)
        XCTAssertEqual(result as? Data, value)
    }
}

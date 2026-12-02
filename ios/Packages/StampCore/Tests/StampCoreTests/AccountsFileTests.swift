import Foundation
import StampCore
import XCTest

final class AccountsFileTests: XCTestCase {
    private func adult(
        _ slot: String, _ name: String = "パパ", _ email: String = "a@example.com", _ password: String = "pw"
    ) -> String {
        #"{"slot":"\#(slot)","displayName":"\#(name)","email":"\#(email)","password":"\#(password)"}"#
    }

    private func file(
        url: String = "https://example.supabase.co", key: String = "sb_publishable_x", adults: [String]? = nil
    ) -> Data {
        let list = adults ?? [adult("adult1", "パパ", "papa@example.com"), adult("adult2", "ママ", "mama@example.com")]
        let adults = list.joined(separator: ",")
        return Data(#"{"supabase":{"url":"\#(url)","publishableKey":"\#(key)"},"adults":[\#(adults)]}"#.utf8)
    }

    private func decode(_ adults: [String]) -> Bool {
        AccountsFile.decode(file(adults: adults)) != nil
    }

    private func pair(_ email1: String, _ email2: String) -> [String] {
        [adult("adult1", "A", email1), adult("adult2", "B", email2)]
    }

    func testEmailComparisonIgnoresCaseAndSpaces() {
        XCTAssertTrue(OwnerSeed.papa.hasEmail(" PAPA@Example.com "))
        XCTAssertFalse(OwnerSeed.papa.hasEmail("mama@example.com"))
    }

    func testValidFile() throws {
        let decoded = try XCTUnwrap(AccountsFile.decode(file()))
        XCTAssertEqual(decoded.url, URL(string: "https://example.supabase.co"))
        XCTAssertEqual(decoded.publishableKey, "sb_publishable_x")
        XCTAssertEqual(decoded.accounts.all.map(\.slot), [.adult1, .adult2])
        XCTAssertEqual(decoded.accounts.all.map(\.displayName), ["パパ", "ママ"])
        XCTAssertEqual(decoded.accounts.account(for: .adult2).email, "mama@example.com")
    }

    func testMissingPiecesAreRejected() {
        XCTAssertNil(AccountsFile.decode(Data("not json".utf8)))
        XCTAssertNil(AccountsFile.decode(Data(#"{"adults":[]}"#.utf8)))
        XCTAssertNil(AccountsFile.decode(Data(#"{"supabase":{"url":"https://x.co"},"adults":[]}"#.utf8)))
        let missingPassword = #"{"slot":"adult2","displayName":"ママ","email":"m@example.com"}"#
        XCTAssertNil(AccountsFile.decode(file(adults: [adult("adult1"), missingPassword])))
    }

    func testEmptyValuesAreRejected() {
        XCTAssertNil(AccountsFile.decode(file(key: "")))
        XCTAssertNil(AccountsFile.decode(file(adults: [adult("adult1", ""), adult("adult2", "ママ", "m@example.com")])))
        XCTAssertNil(AccountsFile.decode(file(adults: [adult("adult1"), adult("adult2", "ママ", "")])))
        XCTAssertNil(AccountsFile.decode(file(adults: [adult("adult1"), adult("adult2", "ママ", "m@example.com", "")])))
    }

    func testAdultCountMustBeExactlyTwo() {
        XCTAssertNil(AccountsFile.decode(file(adults: [adult("adult1")])))
        XCTAssertNil(AccountsFile.decode(file(adults: [])))
        let three = pair("a@example.com", "b@example.com") + [adult("adult3", "C", "c@example.com")]
        XCTAssertNil(AccountsFile.decode(file(adults: three)))
    }

    func testSlotsMustBeAdult1ThenAdult2() {
        XCTAssertFalse(decode(Array(pair("a@example.com", "b@example.com").reversed())))
        XCTAssertFalse(decode([adult("adult1", "A", "a@x.co"), adult("adult1", "B", "b@x.co")]))
    }

    func testSameEmailIsRejected() {
        XCTAssertFalse(decode(pair("same@example.com", "same@example.com")))
        XCTAssertFalse(decode(pair("Same@Example.com", "same@example.com")))
    }

    func testOnlyHttpsUrlIsAccepted() {
        XCTAssertNil(AccountsFile.decode(file(url: "http://example.supabase.co")))
        XCTAssertNil(AccountsFile.decode(file(url: "http://127.0.0.1:54321")))
        XCTAssertNil(AccountsFile.decode(file(url: "ftp://example.co")))
        XCTAssertNil(AccountsFile.decode(file(url: "example.supabase.co")))
        XCTAssertNil(AccountsFile.decode(file(url: "")))
    }

    func testOwnerAccountsInitRejectsBadValues() {
        let papa = OwnerSeed.papa
        let blankName = OwnerAccount(slot: .adult1, displayName: " ", email: "a@x.co", password: "p")
        XCTAssertNil(OwnerAccounts(adult1: blankName, adult2: OwnerSeed.mama))
        let sameEmail = OwnerAccount(slot: .adult2, displayName: "ママ", email: papa.email, password: "p")
        XCTAssertNil(OwnerAccounts(adult1: papa, adult2: sameEmail))
        XCTAssertNil(OwnerAccounts(adult1: OwnerSeed.mama, adult2: papa), "slot の取り違え")
    }
}

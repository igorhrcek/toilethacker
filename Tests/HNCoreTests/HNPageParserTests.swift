import Foundation
import Testing
@testable import HNCore

@Suite("HNPageParser")
struct HNPageParserTests {
    @Test func extractsHiddenInputsInEitherAttributeOrder() {
        let html = """
        <form method="post" action="/r">
          <input type="hidden" name="fnid" value="abc123XYZ">
          <input value="submit-page" name="fnop" type="hidden">
          <input type="hidden" name="hmac" value="deadbeef99">
        </form>
        """
        #expect(HNPageParser.extractInputValue(named: "fnid", in: html) == "abc123XYZ")
        #expect(HNPageParser.extractInputValue(named: "fnop", in: html) == "submit-page")
        #expect(HNPageParser.extractInputValue(named: "hmac", in: html) == "deadbeef99")
        #expect(HNPageParser.extractInputValue(named: "missing", in: html) == nil)
    }

    @Test func extractsActionAuthTokens() {
        let html = """
        <a id='up_51147543' href='vote?id=51147543&amp;how=up&amp;auth=7a8b9c0d1e2f&amp;goto=item%3Fid%3D51147543'>▲</a>
        <a href="fave?id=51147543&amp;auth=1122334455">favorite</a>
        <a href="hide?id=51147543&amp;auth=aabbccdd">hide</a>
        <a href="flag?id=51147543&amp;auth=ff00ee11">flag</a>
        """
        #expect(HNPageParser
            .extractActionAuthToken(action: "vote", itemID: 51_147_543, in: html) == "7a8b9c0d1e2f")
        #expect(HNPageParser
            .extractActionAuthToken(action: "fave", itemID: 51_147_543, in: html) == "1122334455")
        #expect(HNPageParser
            .extractActionAuthToken(action: "hide", itemID: 51_147_543, in: html) == "aabbccdd")
        #expect(HNPageParser
            .extractActionAuthToken(action: "flag", itemID: 51_147_543, in: html) == "ff00ee11")
        #expect(HNPageParser.extractActionAuthToken(action: "vote", itemID: 999, in: html) == nil)
    }

    @Test func extractsStoryIDsInOrderWithoutDuplicates() {
        let html = """
        <tr class="athing submission" id="101"></tr>
        <tr class="athing comtr" id="202"></tr>
        <tr class="athing submission" id="101"></tr>
        <tr class='athing' id='303'></tr>
        """
        #expect(HNPageParser.extractStoryIDs(fromFeedHTML: html) == [101, 202, 303])
    }

    @Test func extractsUserSessionCookie() {
        let headers = [
            "Set-Cookie": "user=pg&xyz987token; expires=Wed, 01-Jan-2030 00:00:00 GMT; path=/; HttpOnly; Secure",
        ]
        #expect(HNPageParser.extractUserCookie(fromHeaders: headers) == "pg&xyz987token")

        let merged = [
            "set-cookie": "theme=light; path=/, user=dang&abc123; path=/; HttpOnly",
        ]
        #expect(HNPageParser.extractUserCookie(fromHeaders: merged) == "dang&abc123")
    }

    @Test func detectsHNErrorsAccurately() {
        #expect(HNPageParser.detectError(inHTML: "Bad login.<br><br>") == .invalidCredentials)
        #expect(HNPageParser
            .detectError(inHTML: "That username is taken. Please choose another.") == .usernameTaken)
        #expect(HNPageParser.detectError(inHTML: "Unknown or expired link.") == .expiredToken)
        #expect(HNPageParser.detectError(inHTML: "You have to be logged in to vote.") == .notAuthenticated)

        if case .rateLimited = HNPageParser
            .detectError(inHTML: "You're posting too fast. Please slow down.")
        {
            // expected
        } else {
            Issue.record("Expected rateLimited error")
        }
    }
}

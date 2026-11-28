//
// jellyfin-sdk-swift is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Foundation
@testable import JellyfinAPI
import Testing

// MARK: - Server parser port

/// Test-only port of the Jellyfin server's `Authorization` header parser.
///
/// Mirrors `AuthorizationContext.GetAuthorizationDictionary` and `GetParts` in
/// https://github.com/jellyfin/jellyfin/blob/v12.1/Jellyfin.Server.Implementations/Security/AuthorizationContext.cs
enum AuthorizationHeaderParser {

    /// Returns the parsed fields, or `nil` if the scheme is not `MediaBrowser`.
    static func parse(_ header: String) -> [String: String]? {
        guard let firstSpace = header.firstIndex(of: " "), header[..<firstSpace] == "MediaBrowser" else { return nil }

        return getParts(String(header[header.index(after: firstSpace)...]))
    }

    static func getParts(_ header: String) -> [String: String] {
        let characters = Array(header)
        var result: [String: String] = [:]
        var escaped = false
        var start = 0
        var key = ""

        for (i, character) in characters.enumerated() {
            if character == "\"" || character == "," {
                // XOR: a quote flips the state, a comma keeps it.
                escaped = !escaped == (character == "\"")

                if character == ",", !escaped {
                    if start < i {
                        result[key] = formDecode(trimmingQuotes(String(characters[start ..< i])))
                        key = ""
                    }

                    start = i + 1
                }
            } else if !escaped, character == "=" {
                key = String(characters[start ..< i]).trimmingCharacters(in: .whitespaces)
                start = i + 1
            }
        }

        if start < characters.count {
            result[key] = formDecode(trimmingQuotes(String(characters[start...])))
        }

        return result
    }

    /// Mirrors .NET `string.Trim('"')`: removes all leading and trailing double quotes.
    static func trimmingQuotes(_ value: String) -> String {
        var slice = Substring(value)

        while slice.first == "\"" {
            slice.removeFirst()
        }
        while slice.last == "\"" {
            slice.removeLast()
        }

        return String(slice)
    }

    /// Mirrors .NET `WebUtility.UrlDecode`: `+` becomes a space, valid `%XX` pairs
    /// become bytes, malformed `%` sequences stay literal, and the bytes are read as UTF-8.
    static func formDecode(_ value: String) -> String {
        let input = Array(value.utf8)
        var bytes: [UInt8] = []
        var i = 0

        while i < input.count {
            let byte = input[i]

            if byte == UInt8(ascii: "+") {
                bytes.append(UInt8(ascii: " "))
            } else if byte == UInt8(ascii: "%"),
                      i + 2 < input.count,
                      let high = hexValue(input[i + 1]),
                      let low = hexValue(input[i + 2])
            {
                bytes.append(high << 4 | low)
                i += 2
            } else {
                bytes.append(byte)
            }

            i += 1
        }

        return String(decoding: bytes, as: UTF8.self)
    }

    private static func hexValue(_ byte: UInt8) -> UInt8? {
        switch byte {
        case UInt8(ascii: "0") ... UInt8(ascii: "9"): byte - UInt8(ascii: "0")
        case UInt8(ascii: "a") ... UInt8(ascii: "f"): byte - UInt8(ascii: "a") + 10
        case UInt8(ascii: "A") ... UInt8(ascii: "F"): byte - UInt8(ascii: "A") + 10
        default: nil
        }
    }
}

// MARK: - Helpers

/// Deterministic generator so property-style failures are reproducible.
struct SplitMix64: RandomNumberGenerator {

    private var state: UInt64

    init(seed: UInt64) {
        state = seed
    }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

enum HeaderField: String, CaseIterable, Sendable, CustomTestStringConvertible {
    case client = "Client"
    case version = "Version"
    case deviceID = "DeviceId"
    case device = "Device"
    case token = "Token"

    var testDescription: String {
        rawValue
    }
}

private let unreservedCharacters = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
private let reservedCharacters: [Character] = ["+", ",", "=", "\"", "%", "'", " ", "ü", "リ", "\n"]

/// Trims surrounding whitespace and newlines, then replaces each remaining newline with a space.
func normalize(_ value: String) -> String {
    value
        .trimmingCharacters(in: .whitespacesAndNewlines)
        .split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
        .joined(separator: " ")
}

/// Independent RFC 3986 unreserved-set percent-encoder used to compute expected headers.
func percentEncoded(_ value: String) -> String {
    let unreserved = Set(unreservedCharacters.map { $0.asciiValue! })

    return value.utf8.reduce(into: "") { result, byte in
        if unreserved.contains(byte) {
            result.append(Character(Unicode.Scalar(byte)))
        } else {
            result += String(format: "%%%02X", byte)
        }
    }
}

func isBugCondition(_ values: [String]) -> Bool {
    values.contains { value in
        let normalized = normalize(value)
        return normalized != value || normalized.isEmpty || !normalized.allSatisfy(unreservedCharacters.contains)
    }
}

/// Configured values in header order, with `Token` only when set.
func configuredFields(of client: JellyfinClient) -> [(HeaderField, String)] {
    var fields: [(HeaderField, String)] = [
        (.client, client.configuration.client),
        (.version, client.configuration.version),
        (.deviceID, client.configuration.deviceID),
        (.device, client.configuration.deviceName),
    ]

    if let accessToken = client.accessToken {
        fields.append((.token, accessToken))
    }

    return fields
}

func expectedHeader(for client: JellyfinClient) -> String {
    let fields = configuredFields(of: client)
        .map { "\($0.0.rawValue)=\"\(percentEncoded(normalize($0.1)))\"" }
        .joined(separator: ", ")

    return "MediaBrowser \(fields)"
}

/// Returns a description of every way the header fails Property 1, or an empty array.
func roundTripFailures(for client: JellyfinClient) -> [String] {
    let header = client.authorizationHeaders
    var failures: [String] = []

    if !header.allSatisfy(\.isASCII) {
        failures.append("header is not ASCII-only: \(header.debugDescription)")
    }
    if header.contains(where: { $0 == "\r" || $0 == "\n" || $0 == "\r\n" }) {
        failures.append("header contains CR/LF: \(header.debugDescription)")
    }

    guard let parts = AuthorizationHeaderParser.parse(header) else {
        return failures + ["header did not parse: \(header.debugDescription)"]
    }

    for (field, value) in configuredFields(of: client) {
        let expected = normalize(value)
        let actual = parts[field.rawValue]

        if actual != expected {
            failures.append(
                "\(field.rawValue): expected \(expected.debugDescription), got \(actual.debugDescription) (header: \(header.debugDescription))"
            )
        }
    }

    return failures
}

private func randomString(from alphabet: [Character], length: ClosedRange<Int>, using rng: inout SplitMix64) -> String {
    let count = Int.random(in: length, using: &rng)
    return String((0 ..< count).map { _ in alphabet.randomElement(using: &rng)! })
}

// MARK: - Tests

struct JellyfinClientAuthorizationHeaderTests {

    // MARK: Parser port

    @Test
    func `parser port decodes percent-encoded comma inside quoted value`() throws {
        let parts = try #require(AuthorizationHeaderParser.parse(#"MediaBrowser Client="a", Device="b%2Cc""#))

        #expect(parts == ["Client": "a", "Device": "b,c"])
    }

    @Test
    func `parser port decodes plus as space`() throws {
        let parts = try #require(AuthorizationHeaderParser.parse(#"MediaBrowser Version="1.0.0+5""#))

        #expect(parts["Version"] == "1.0.0 5")
    }

    @Test
    func `parser port leaves malformed percent sequences literal`() {
        #expect(AuthorizationHeaderParser.formDecode("100%") == "100%")
        #expect(AuthorizationHeaderParser.formDecode("a%zzb") == "a%zzb")
        #expect(AuthorizationHeaderParser.formDecode("a%4") == "a%4")
        #expect(AuthorizationHeaderParser.formDecode("%E3%83%AA") == "リ")
    }

    @Test
    func `parser port splits unquoted fields and rejects other schemes`() throws {
        let parts = try #require(AuthorizationHeaderParser.parse("MediaBrowser Client=a, Device=Living Room, TV"))

        #expect(parts["Client"] == "a")
        #expect(parts["Device"] == "Living Room")
        #expect(AuthorizationHeaderParser.parse("Bearer abc") == nil)
    }

    // MARK: Property 1 - concrete exploration cases

    @Test
    func `version with plus round-trips`() throws {
        let client = try TestConnection.makeClient(version: "1.0.0+5")

        #expect(roundTripFailures(for: client) == [])
    }

    @Test
    func `device name with comma round-trips`() throws {
        let client = try TestConnection.makeClient(deviceName: "Living Room, TV")

        #expect(roundTripFailures(for: client) == [])
    }

    @Test
    func `device name with equals round-trips`() throws {
        let client = try TestConnection.makeClient(deviceName: "a=b")

        #expect(roundTripFailures(for: client) == [])
    }

    @Test
    func `unbalanced quotes do not corrupt token`() throws {
        let client = try TestConnection.makeClient(
            accessToken: "abc123",
            client: "Acme \"Pro",
            deviceName: "12\" TV"
        )

        #expect(roundTripFailures(for: client) == [])
    }

    @Test
    func `device name with percent sequence round-trips`() throws {
        let client = try TestConnection.makeClient(deviceName: "100%41")

        #expect(roundTripFailures(for: client) == [])
    }

    @Test(arguments: ["リビング", "Wohnzimmer-Fernseher ü"])
    func `non-ASCII device name is encoded and round-trips`(deviceName: String) throws {
        let client = try TestConnection.makeClient(deviceName: deviceName)

        #expect(roundTripFailures(for: client) == [])
    }

    @Test(arguments: [
        ("  Tests\n", "Tests"),
        ("Living\nRoom", "Living Room"),
        ("Living\r\nRoom", "Living Room"),
    ])
    func `whitespace and newlines are normalized`(deviceName: String, expected: String) throws {
        let client = try TestConnection.makeClient(deviceName: deviceName)

        #expect(normalize(deviceName) == expected)
        #expect(roundTripFailures(for: client) == [])
    }

    @Test(arguments: ["+", ",", "=", "\"", "%", "'", " ", "ü", "リ"], [HeaderField.device, .version, .token])
    func `reserved character round-trips`(character: String, field: HeaderField) throws {
        let value = "a\(character)b"
        let client = switch field {
        case .device: try TestConnection.makeClient(deviceName: value)
        case .version: try TestConnection.makeClient(version: value)
        case .token: try TestConnection.makeClient(accessToken: value)
        default: preconditionFailure("unsupported field \(field)")
        }

        #expect(roundTripFailures(for: client) == [])
        #expect(client.authorizationHeaders.contains("\(field.rawValue)=\"\(percentEncoded(value))\""))
    }

    // MARK: Property 1 - seeded property

    @Test
    func `reserved-character values round-trip through the server parser`() throws {
        var rng = SplitMix64(seed: 0x5EED_0001)
        let alphabet = unreservedCharacters + reservedCharacters
        var counterexamples: [String] = []

        for index in 0 ..< 200 {
            var value: String
            repeat {
                value = randomString(from: alphabet, length: 1 ... 12, using: &rng)
            } while !isBugCondition([value])

            let field = HeaderField.allCases[index % HeaderField.allCases.count]
            let client = switch field {
            case .client: try TestConnection.makeClient(client: value)
            case .version: try TestConnection.makeClient(version: value)
            case .deviceID: try TestConnection.makeClient(deviceID: value)
            case .device: try TestConnection.makeClient(deviceName: value)
            case .token: try TestConnection.makeClient(accessToken: value)
            }

            let failures = roundTripFailures(for: client)
            if !failures.isEmpty {
                counterexamples.append("#\(index) \(field.rawValue)=\(value.debugDescription): \(failures[0])")
            }
        }

        #expect(
            counterexamples.isEmpty,
            "\(counterexamples.count) of 200 failed. First: \(counterexamples.prefix(3).joined(separator: " | "))"
        )
    }

    // MARK: Property 3 - fixed, quoted format

    @Test
    func `plain header without token has exact format`() throws {
        let client = try TestConnection.makeClient(deviceID: "0000")

        #expect(
            client.authorizationHeaders ==
                #"MediaBrowser Client="JellyfinSDKTests", Version="\#(TestConnection.version)", DeviceId="jellyfin-sdk-swift-0000", Device="Tests""#
        )
    }

    @Test
    func `plain header with token has exact format`() throws {
        let client = try TestConnection.makeClient(deviceID: "0000", accessToken: "0123abcd")

        #expect(
            client.authorizationHeaders ==
                #"MediaBrowser Client="JellyfinSDKTests", Version="\#(TestConnection.version)", DeviceId="jellyfin-sdk-swift-0000", Device="Tests", Token="0123abcd""#
        )
    }

    @Test
    func `seeded inputs produce ordered, quoted, encoded and deterministic header`() throws {
        var rng = SplitMix64(seed: 0x5EED_0003)
        let alphabet = unreservedCharacters + reservedCharacters
        var counterexamples: [String] = []

        for index in 0 ..< 200 {
            let client = try TestConnection.makeClient(
                deviceID: randomString(from: alphabet, length: 0 ... 12, using: &rng),
                accessToken: Bool.random(using: &rng) ? randomString(from: alphabet, length: 0 ... 12, using: &rng) : nil,
                client: randomString(from: alphabet, length: 0 ... 12, using: &rng),
                deviceName: randomString(from: alphabet, length: 0 ... 12, using: &rng),
                version: randomString(from: alphabet, length: 0 ... 12, using: &rng)
            )

            let header = client.authorizationHeaders
            let expected = expectedHeader(for: client)

            if header != expected {
                counterexamples.append("#\(index): expected \(expected.debugDescription), got \(header.debugDescription)")
            } else if client.authorizationHeaders != header {
                counterexamples.append("#\(index): header changed between builds")
            }
        }

        #expect(
            counterexamples.isEmpty,
            "\(counterexamples.count) of 200 failed. First: \(counterexamples.prefix(3).joined(separator: " | "))"
        )
    }

    // MARK: Property 2 - preservation of plain values and Token presence

    //
    // **Validates: Requirements 3.1, 3.2, 3.3, 3.4, 3.7**

    @Test
    func `plain values without token parse to exactly the configured fields`() throws {
        let client = try TestConnection.makeClient()
        let header = client.authorizationHeaders

        #expect(header.hasPrefix("MediaBrowser "))
        #expect(AuthorizationHeaderParser.parse(header) == expectedParts(for: client))
        #expect(AuthorizationHeaderParser.parse(header)?["Token"] == nil)
    }

    @Test
    func `plain values with token parse to the configured fields and token`() throws {
        let client = try TestConnection.makeClient(accessToken: "0000000000000000000000000000dead")
        let header = client.authorizationHeaders

        #expect(header.hasPrefix("MediaBrowser "))
        #expect(AuthorizationHeaderParser.parse(header) == expectedParts(for: client))
        #expect(AuthorizationHeaderParser.parse(header)?["Token"] == "0000000000000000000000000000dead")
    }

    @Test
    func `unreserved values parse back unchanged with and without token`() throws {
        var rng = SplitMix64(seed: 0x5EED_0002)
        var counterexamples: [String] = []

        for index in 0 ..< 200 {
            let client = try TestConnection.makeClient(
                deviceID: randomString(from: unreservedCharacters, length: 1 ... 12, using: &rng),
                accessToken: index.isMultiple(of: 2) ? randomString(from: unreservedCharacters, length: 1 ... 12, using: &rng) : nil,
                client: randomString(from: unreservedCharacters, length: 1 ... 12, using: &rng),
                deviceName: randomString(from: unreservedCharacters, length: 1 ... 12, using: &rng),
                version: randomString(from: unreservedCharacters, length: 1 ... 12, using: &rng)
            )
            let header = client.authorizationHeaders
            let expected = expectedParts(for: client)
            let actual = AuthorizationHeaderParser.parse(header)

            if !header.hasPrefix("MediaBrowser ") || actual != expected {
                counterexamples.append(
                    "#\(index): expected \(expected), got \(actual.debugDescription) (header: \(header.debugDescription))"
                )
            }
        }

        #expect(
            counterexamples.isEmpty,
            "\(counterexamples.count) of 200 failed. First: \(counterexamples.prefix(3).joined(separator: " | "))"
        )
    }

    /// `configuration` has a private setter, so the token is changed through the real
    /// `signIn` and `signOut` paths against a local `URLProtocol` server.
    @Test
    func `token changes are reflected in the next header`() async throws {
        let sessionConfiguration = URLSessionConfiguration.ephemeral
        sessionConfiguration.protocolClasses = [AuthURLProtocol.self]
        let client = try TestConnection.makeClient(
            url: "https://auth.example",
            sessionConfiguration: sessionConfiguration
        )

        #expect(AuthorizationHeaderParser.parse(client.authorizationHeaders)?["Token"] == nil)

        try await client.signIn(username: "firsttoken0001", password: "")
        #expect(AuthorizationHeaderParser.parse(client.authorizationHeaders) == expectedParts(for: client))
        #expect(AuthorizationHeaderParser.parse(client.authorizationHeaders)?["Token"] == "firsttoken0001")

        try await client.signIn(username: "secondtoken0002", password: "")
        #expect(AuthorizationHeaderParser.parse(client.authorizationHeaders)?["Token"] == "secondtoken0002")

        try await client.signOut()
        let parts = AuthorizationHeaderParser.parse(client.authorizationHeaders)
        #expect(parts == expectedParts(for: client))
        #expect(parts?["Token"] == nil)
    }
}

/// Expected server-visible fields for a client whose values are all plain.
private func expectedParts(for client: JellyfinClient) -> [String: String] {
    Dictionary(uniqueKeysWithValues: configuredFields(of: client).map { ($0.0.rawValue, $0.1) })
}

/// Answers `AuthenticateByName` with the request's username as the access token, and any other request with 204.
private final class AuthURLProtocol: URLProtocol, @unchecked Sendable {

    override class func canInit(with request: URLRequest) -> Bool {
        request.url?.host == "auth.example"
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func startLoading() {
        do {
            let url = try #require(request.url)
            var statusCode = 204
            var data = Data()

            if url.path.hasSuffix("/AuthenticateByName") {
                let body = try JSONSerialization.jsonObject(with: readBody()) as? [String: Any]
                let username = try #require(body?["Username"] as? String)
                data = try JSONSerialization.data(withJSONObject: ["AccessToken": username])
                statusCode = 200
            }

            let response = try #require(HTTPURLResponse(
                url: url,
                statusCode: statusCode,
                httpVersion: "HTTP/1.1",
                headerFields: ["Content-Type": "application/json"]
            ))
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}

    private func readBody() throws -> Data {
        if let body = request.httpBody {
            return body
        }

        let stream = try #require(request.httpBodyStream)
        stream.open()
        defer { stream.close() }

        var body = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while true {
            let count = stream.read(&buffer, maxLength: buffer.count)
            if count < 0 {
                throw stream.streamError ?? URLError(.cannotDecodeRawData)
            }
            if count == 0 {
                break
            }
            body.append(contentsOf: buffer.prefix(count))
        }
        return body
    }
}

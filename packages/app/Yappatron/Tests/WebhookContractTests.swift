import Foundation
import XCTest
@testable import Yappatron

final class WebhookContractTests: XCTestCase {
    override func tearDown() {
        StubURLProtocol.requestHandler = nil
        super.tearDown()
    }

    func testGhostWebhookRequestIncludesBearerAndDurableDeliveryID() async throws {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubURLProtocol.self]
        let session = URLSession(configuration: config)
        let client = WebhookClient(session: session)
        let payload = TranscriptWebhookPayload(
            text: "contract canary",
            sessionID: "test-session",
            sequence: 1
        )

        StubURLProtocol.requestHandler = { request in
            XCTAssertEqual(request.httpMethod, "POST")
            XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer test-bearer-token")
            XCTAssertEqual(request.value(forHTTPHeaderField: "Content-Type"), "application/json")

            let body = try requestBodyData(request)
            let json = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
            XCTAssertEqual(json["deliveryId"] as? String, payload.event_id)
            XCTAssertEqual(json["event_id"] as? String, payload.event_id)
            XCTAssertEqual(json["event_type"] as? String, "yappatron.utterance.v1")
            XCTAssertEqual(json["source"] as? String, "yappatron-mac")
            XCTAssertEqual(json["channelId"] as? String, "voice")
            XCTAssertEqual(json["text"] as? String, "contract canary")

            return (HTTPURLResponse(
                url: try XCTUnwrap(request.url),
                statusCode: 202,
                httpVersion: "HTTP/1.1",
                headerFields: ["Content-Type": "application/json"]
            )!, Data(#"{"ok":true,"processed":true}"#.utf8))
        }

        try await client.send(
            payload,
            to: "http://127.0.0.1:3018/input/webhook",
            bearerToken: "test-bearer-token"
        )
    }

    func testProtectedTokenFileIsLoadedAndLoosePermissionsFailClosed() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("yappatron-webhook-test-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let tokenFile = directory.appendingPathComponent("token")
        let expected = String(repeating: "a", count: 64)
        try Data("\(expected)\n".utf8).write(to: tokenFile, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: tokenFile.path)

        XCTAssertEqual(try WebhookBearerTokenFile.load(from: tokenFile.path), expected)

        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: tokenFile.path)
        XCTAssertThrowsError(try WebhookBearerTokenFile.load(from: tokenFile.path)) { error in
            guard case WebhookBearerTokenFile.TokenError.insecurePermissions = error else {
                return XCTFail("Expected insecure-permissions failure, got \(error)")
            }
        }
    }

    func testProcessingResponseRemainsRetryableWithTheSameDeliveryID() {
        XCTAssertTrue(WebhookClient.WebhookError.http(425, #"{"state":"processing"}"#).isTransient)
    }

    func testEmptyTokenFileConfigurationAllowsNonAuthenticatedWebhookTargets() throws {
        XCTAssertNil(try WebhookBearerTokenFile.load(from: "  "))
    }
}

private func requestBodyData(_ request: URLRequest) throws -> Data {
    if let body = request.httpBody { return body }
    let stream = try XCTUnwrap(request.httpBodyStream)
    stream.open()
    defer { stream.close() }

    var result = Data()
    var buffer = [UInt8](repeating: 0, count: 4096)
    while stream.hasBytesAvailable {
        let count = stream.read(&buffer, maxLength: buffer.count)
        if count < 0 { throw stream.streamError ?? URLError(.cannotDecodeContentData) }
        if count == 0 { break }
        result.append(buffer, count: count)
    }
    return result
}

private final class StubURLProtocol: URLProtocol {
    static var requestHandler: ((URLRequest) throws -> (HTTPURLResponse, Data))?

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let handler = Self.requestHandler else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }

        do {
            let (response, data) = try handler(request)
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}
}

import Foundation
import Testing
@testable import TriFectaSettingsCore

struct ReleaseCheckTests {
  @Test func compareVersions() {
    #expect(ReleaseCheck.isNewer(current: "1.1.7", latest: "v1.1.10"))
    #expect(!ReleaseCheck.isNewer(current: "1.1.7", latest: "v1.1.7"))
    #expect(!ReleaseCheck.isNewer(current: "1.1", latest: "v1.1.0"))
    #expect(!ReleaseCheck.isNewer(current: "1.1.7", latest: "win-v1.1.8"))
    #expect(!ReleaseCheck.isNewer(current: "未知", latest: "v1.1.8"))
  }

  @Test func installedVersionExcludesBuildNumber() throws {
    let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: file) }
    try PropertyListEncoder().encode(["CFBundleShortVersionString": "1.1.7", "CFBundleVersion": "42"]).write(to: file)
    #expect(ReleaseCheck.installedVersion(at: file) == "1.1.7")
  }

  @Test func limitedAPIUsesWebRedirect() async throws {
    let config = URLSessionConfiguration.ephemeral
    config.protocolClasses = [LimitedAPI.self]
    let session = URLSession(configuration: config)
    let tag = try await ReleaseCheck.latest(repo: "thesadbee/TriFecta", session: session)
    #expect(tag == "v1.1.8")
    await #expect(throws: URLError.self) {
      try await ReleaseCheck.latest(repo: "other/project", session: session)
    }
  }
}

private final class LimitedAPI: URLProtocol {
  override class func canInit(with request: URLRequest) -> Bool { true }
  override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
  override func startLoading() {
    let api = request.url?.host == "api.github.com"
    let url = api ? request.url! : URL(string: "https://github.com/thesadbee/TriFecta/releases/tag/v1.1.8")!
    let response = HTTPURLResponse(url: url, statusCode: api ? 403 : 200, httpVersion: nil, headerFields: nil)!
    client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
    client?.urlProtocolDidFinishLoading(self)
  }
  override func stopLoading() {}
}

import Foundation
import MerjaKit
import Synchronization
import Testing
#if canImport(FoundationNetworking)
  import FoundationNetworking
#endif

@testable import MerjaSSH

struct TailscaleAccountTests {
  private static let devices = """
    {"devices":[
      {"os":"linux","hostname":"vps","addresses":["fd7a:115c:a1e0::1","100.80.1.2"],"lastSeen":"2026-03-04T05:06:07Z"},
      {"os":"linux","hostname":"box","addresses":["100.80.1.3"]},
      {"os":"macOS","hostname":"mac","addresses":["100.80.1.4"]},
      {"os":"linux","hostname":"odd","addresses":["10.0.0.1"]}
    ]}
    """

  @Test func anOAuthKeyIsExchangedThenOnlyLinuxMachinesAreKept() async throws {
    let asked = Box()
    let account = TailscaleAccount { request in
      asked.requests.withLock { $0.append(request) }
      let token = request.url!.path.hasSuffix("oauth/token")
      return (Data((token ? #"{"access_token":"abc"}"# : Self.devices).utf8), 200)
    }
    let found = try await account.machines(key: " tskey-client-kID123-secretXYZ \n")
    #expect(found.map(\.name) == ["vps", "box"] && found.map(\.address) == ["100.80.1.2", "100.80.1.3"])
    #expect(found[0].lastSeen == Date(timeIntervalSince1970: 1_772_600_767) && found[1].lastSeen == nil)
    let requests = asked.requests.withLock { $0 }
    #expect(String(decoding: requests[0].httpBody!, as: UTF8.self)
      == "grant_type=client_credentials&client_id=kID123&client_secret=tskey-client-kID123-secretXYZ")
    #expect(requests[1].value(forHTTPHeaderField: "Authorization") == "Bearer abc")
    #expect(requests[1].url?.absoluteString == "https://api.tailscale.com/api/v2/tailnet/-/devices")
  }

  @Test func refusalsAreTold() async {
    let denied = TailscaleAccount { _ in (Data(), 401) }
    await #expect(throws: TailscaleAccount.Refusal.refused) { try await denied.machines(key: "tskey-api-k-s") }
    let silent = TailscaleAccount { _ in throw URLError(.notConnectedToInternet) }
    await #expect(throws: TailscaleAccount.Refusal.unreachable) { try await silent.machines(key: "tskey-api-k-s") }
    for key in ["", "tskey-auth-k-s", "tskey-api-a&b=c", "tskey-client-x"] {
      await #expect(throws: TailscaleAccount.Refusal.invalidKey) { try await denied.machines(key: key) }
    }
  }

  private final class Box: Sendable {
    let requests = Mutex<[URLRequest]>([])
  }
}

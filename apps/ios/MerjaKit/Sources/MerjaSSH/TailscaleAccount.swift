import Foundation
import MerjaKit
#if canImport(FoundationNetworking)
  import FoundationNetworking
#endif

/// Liste des machines d'un réseau Tailscale, avec une clé collée par l'utilisateur. La clé n'est ni
/// enregistrée ni journalisée.
public struct TailscaleAccount: Sendable {
  public enum Refusal: Error, Equatable, Sendable {
    case invalidKey, refused, unreachable, unreadable
  }

  /// Rend le corps et le code HTTP.
  public typealias Loader = @Sendable (URLRequest) async throws -> (Data, Int)

  public static let download: Loader = { request in
    let (data, response) = try await URLSession(configuration: .ephemeral).data(for: request)
    return (data, (response as? HTTPURLResponse)?.statusCode ?? 0)
  }

  private let load: Loader

  public init(load: @escaping Loader = TailscaleAccount.download) { self.load = load }

  public func machines(key: String) async throws(Refusal) -> [Machine] {
    let key = key.trimmingCharacters(in: .whitespacesAndNewlines)
    guard key.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") }) else { throw .invalidKey }
    let token: String
    if key.hasPrefix("tskey-api-") {
      token = key
    } else if key.hasPrefix("tskey-client-") {
      token = try await exchange(key)
    } else {
      throw .invalidKey
    }
    var request = URLRequest(url: URL(string: "https://api.tailscale.com/api/v2/tailnet/-/devices")!)
    request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
    struct List: Decodable {
      struct Device: Decodable {
        var os: String?
        var hostname: String?
        var addresses: [String]?
        var lastSeen: String?
      }
      var devices: [Device]
    }
    let list: List = try await answer(request)
    let dates = ISO8601DateFormatter()
    return list.devices.compactMap { device in
      guard device.os == "linux", let address = device.addresses?.first(where: Doorstep.isTailscale) else { return nil }
      return Machine(address: address, name: device.hostname, kind: .linux, lastSeen: device.lastSeen.flatMap(dates.date(from:)))
    }
  }

  private func exchange(_ key: String) async throws(Refusal) -> String {
    // « tskey-client-<identifiant>-<secret> » : la clé entière sert de secret.
    let parts = key.split(separator: "-")
    guard parts.count >= 4 else { throw .invalidKey }
    var request = URLRequest(url: URL(string: "https://api.tailscale.com/api/v2/oauth/token")!)
    request.httpMethod = "POST"
    request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
    request.httpBody = Data("grant_type=client_credentials&client_id=\(parts[2])&client_secret=\(key)".utf8)
    struct Token: Decodable { var access_token: String }
    let token: Token = try await answer(request)
    return token.access_token
  }

  private func answer<Value: Decodable>(_ request: URLRequest) async throws(Refusal) -> Value {
    let reply: (Data, Int)
    do { reply = try await load(request) } catch { throw .unreachable }
    if reply.1 == 401 || reply.1 == 403 { throw .refused }
    guard reply.1 == 200, let value = try? JSONDecoder().decode(Value.self, from: reply.0) else { throw .unreadable }
    return value
  }
}

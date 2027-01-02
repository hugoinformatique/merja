import Foundation
import MerjaKit
import NIOCore
import NIOPosix
#if canImport(Darwin)
  import Darwin
#elseif canImport(Glibc)
  import Glibc
#endif

/// Ce qu'un port a répondu. `banner` à `nil` : la connexion s'est ouverte sans bannière à temps.
public struct PortAnswer: Sendable, Equatable {
  public var banner: String?
  public init(banner: String?) { self.banner = banner }
}

/// `nil` : rien n'écoute.
public typealias PortKnock = @Sendable (_ address: String, _ port: Int) async -> PortAnswer?

public enum Knock {
  /// Se connecte et lit la bannière, sans rien envoyer.
  public static let ssh: PortKnock = { address, port in
    let loop = MultiThreadedEventLoopGroup.singleton.next()
    let heard = loop.makePromise(of: String?.self)
    let bootstrap = ClientBootstrap(group: loop).connectTimeout(.milliseconds(900)).channelInitializer { channel in
      channel.eventLoop.makeCompletedFuture { try channel.pipeline.syncOperations.addHandler(Listener(heard: heard)) }
    }
    guard !Task.isCancelled, let channel = try? await bootstrap.connect(host: address, port: port).get() else {
      heard.succeed(nil)
      return nil
    }
    let deadline = loop.scheduleTask(in: .seconds(2)) { heard.succeed(nil) }
    defer {
      deadline.cancel()
      channel.close(promise: nil)
    }
    let banner = await withTaskCancellationHandler {
      try? await heard.futureResult.get()
    } onCancel: {
      channel.close(promise: nil)
    }
    return PortAnswer(banner: banner)
  }

  private final class Listener: ChannelInboundHandler {
    typealias InboundIn = ByteBuffer
    private let heard: EventLoopPromise<String?>
    private var text: [UInt8] = []

    init(heard: EventLoopPromise<String?>) { self.heard = heard }

    func channelRead(context: ChannelHandlerContext, data: NIOAny) {
      text.append(contentsOf: unwrapInboundIn(data).readableBytesView)
      if let banner = bannerLine(text) {
        heard.succeed(String(banner.prefix(255)))
      } else if text.count > 4096 {
        heard.succeed(nil)
      }
    }

    func channelInactive(context: ChannelHandlerContext) { heard.succeed(nil) }
    func errorCaught(context: ChannelHandlerContext, error: any Error) { context.close(promise: nil) }
  }

  /// `width` essais à la fois ; chaque machine est rendue dès qu'elle répond. Arrêté avec son lecteur.
  static func sweep<Target: Sendable>(
    _ targets: [Target], width: Int, _ probe: @escaping @Sendable (Target) async -> Machine?
  ) -> AsyncStream<Machine> {
    AsyncStream { found in
      let task = Task {
        await withTaskGroup(of: Machine?.self) { group in
          var rest = targets.makeIterator()
          for _ in 0..<width {
            if let target = rest.next() { group.addTask { await probe(target) } }
          }
          while let machine = await group.next() {
            if let machine { found.yield(machine) }
            if !Task.isCancelled, let target = rest.next() { group.addTask { await probe(target) } }
          }
        }
        found.finish()
      }
      found.onTermination = { _ in task.cancel() }
    }
  }
}

/// Cherche des serveurs SSH sur le réseau local.
public enum LocalScan {
  public static let most = 1022

  /// Les adresses du réseau, sans la sienne. Un réseau plus large que /22 est réduit au /22 qui nous contient.
  public static func addresses(address: String, mask: String) -> [String] {
    guard let own = number(address), let given = number(mask),
      // Un masque est une suite de uns puis de zéros.
      (~given & (~given &+ 1)) == 0
    else { return [] }
    let mask = max(given, 0xFFFF_FC00)
    let base = own & mask
    let last = base | ~mask
    guard last - base > 1 else { return [] }
    return (base + 1..<last).filter { $0 != own }.map { "\($0 >> 24).\($0 >> 16 & 255).\($0 >> 8 & 255).\($0 & 255)" }
  }

  private static func number(_ text: String) -> UInt32? {
    let parts = text.split(separator: ".", omittingEmptySubsequences: false).map { UInt8($0) }
    guard parts.count == 4 else { return nil }
    var value: UInt32 = 0
    for part in parts {
      guard let part else { return nil }
      value = value << 8 | UInt32(part)
    }
    return value
  }

  public static func machines(address: String, mask: String, knock: @escaping PortKnock = Knock.ssh) -> AsyncStream<Machine> {
    Knock.sweep(addresses(address: address, mask: mask), width: 64) { address in
      guard let banner = await knock(address, 22)?.banner else { return nil }
      return Machine(address: address, banner: banner, kind: SSHBanner.kind(banner))
    }
  }

  /// Adresse et masque du Wi-Fi (`en0` sur un iPhone). `nil` : pas de Wi-Fi.
  public static func wifi(interface: String = "en0") -> (address: String, mask: String)? {
    var list: UnsafeMutablePointer<ifaddrs>?
    guard getifaddrs(&list) == 0 else { return nil }
    defer { freeifaddrs(list) }
    func text(_ pointer: UnsafeMutablePointer<sockaddr>) -> String {
      pointer.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { pointer in
        let value = UInt32(bigEndian: pointer.pointee.sin_addr.s_addr)
        return "\(value >> 24).\(value >> 16 & 255).\(value >> 8 & 255).\(value & 255)"
      }
    }
    var next = list
    while let entry = next {
      next = entry.pointee.ifa_next
      if String(cString: entry.pointee.ifa_name) == interface, let address = entry.pointee.ifa_addr,
        let mask = entry.pointee.ifa_netmask, Int32(address.pointee.sa_family) == AF_INET
      {
        return (text(address), text(mask))
      }
    }
    return nil
  }
}

/// iOS ne donne pas la liste du réseau Tailscale : on essaie des noms courants, que MagicDNS résout.
public enum TailnetNames {
  public static let names = [
    "ubuntu", "debian", "raspberrypi", "raspberry", "pi", "server", "serveur", "vps", "homelab", "home", "lab", // fr : noms de machines essayés
    "proxmox", "pve", "nas", "docker", "linux", "dev", "box", "node", "host", "cloud", "srv", "mini", "nuc",
    "desktop", "workstation", "worker", "agent",
  ]

  public typealias Resolver = @Sendable (String) async -> [String]

  public static let resolve: Resolver = { name in
    // `getaddrinfo` bloque : il a son propre fil.
    await withCheckedContinuation { continuation in
      DispatchQueue.global().async {
        let found = (try? resolveIPv4(name)) ?? []
        continuation.resume(returning: found)
      }
    }
  }

  private static func resolveIPv4(_ name: String) throws -> [String] {
    var hints = addrinfo()
    hints.ai_family = AF_INET
    var list: UnsafeMutablePointer<addrinfo>?
    guard getaddrinfo(name, nil, &hints, &list) == 0 else { return [] }
    defer { freeaddrinfo(list) }
    var found: [String] = []
    var next = list
    while let entry = next {
      next = entry.pointee.ai_next
      if let address = entry.pointee.ai_addr {
        address.withMemoryRebound(to: sockaddr_in.self, capacity: 1) {
          let value = UInt32(bigEndian: $0.pointee.sin_addr.s_addr)
          found.append("\(value >> 24).\(value >> 16 & 255).\(value >> 8 & 255).\(value & 255)")
        }
      }
    }
    return found
  }

  /// Une machine à plusieurs noms n'est rendue qu'une fois.
  public static func machines(
    names: [String] = names, resolve: @escaping Resolver = resolve, knock: @escaping PortKnock = Knock.ssh
  ) -> AsyncStream<Machine> {
    let seen = Seen()
    return Knock.sweep(names, width: 8) { name in
      guard let address = await resolve(name).first(where: Doorstep.isTailscale), await seen.first(address),
        let answer = await knock(address, 22)
      else { return nil }
      return Machine(address: address, name: name, banner: answer.banner, kind: answer.banner.map(SSHBanner.kind) ?? .unknown)
    }
  }

  private actor Seen {
    private var addresses: Set<String> = []
    func first(_ address: String) -> Bool { addresses.insert(address).inserted }
  }
}

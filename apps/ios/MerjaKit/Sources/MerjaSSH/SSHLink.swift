import Crypto
import Foundation
import NIOCore
import NIOPosix
import NIOSSH
import Synchronization

/// Moyens d'authentification qu'un serveur propose et que cette bibliothèque sait employer. La saisie au
/// clavier (`keyboard-interactive`) n'en fait pas partie : swift-nio-ssh ne la connaît pas.
public struct SSHMethods: OptionSet, Hashable, Sendable {
  public let rawValue: Int
  public init(rawValue: Int) { self.rawValue = rawValue }
  public static let password = SSHMethods(rawValue: 1)
  public static let publicKey = SSHMethods(rawValue: 2)
}

public enum SSHSecret: Sendable {
  /// Tailscale SSH : le réseau a déjà identifié l'utilisateur.
  case none
  case password(String)
  case key(PhoneKey)
}

public enum SSHFailure: Error, Equatable, Sendable {
  case unreachable(String)
  /// `notice` : ce que le serveur a affiché en attendant (Tailscale SSH y met une adresse à ouvrir).
  case timeout(notice: String?)
  case notSSH
  /// Rien de secret n'a été envoyé.
  case hostKeyChanged(shown: String)
  case refused(remaining: SSHMethods)
  case interrupted
  /// Aucun algorithme commun : clé d'hôte RSA seule, serveur sans AES-GCM…
  case incompatible
  case tooLarge
  case cancelled
}

public struct SSHProbe: Equatable, Sendable {
  /// `SHA256:…`, comme l'affiche `ssh`.
  public var fingerprint: String
  public var algorithm: String
  public var methods: SSHMethods
  /// Entré sans rien envoyer (Tailscale SSH).
  public var open: Bool
  public var banner: String

  /// Publics pour que l'app puisse jouer un faux serveur dans ses parcours.
  public init(fingerprint: String, algorithm: String, methods: SSHMethods, open: Bool, banner: String) {
    (self.fingerprint, self.algorithm, self.methods, self.open, self.banner) = (fingerprint, algorithm, methods, open, banner)
  }
}

public struct SSHOutput: Equatable, Sendable {
  /// `nil` : le serveur n'a pas donné de code (programme tué par un signal).
  public var code: Int?
  public var stdout: Data
  public var stderr: Data
  public var success: Bool { code == 0 }
  public var text: String { String(decoding: stdout, as: UTF8.self) }
  public var errorText: String { String(decoding: stderr, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines) }
  public init(code: Int?, stdout: Data = Data(), stderr: Data = Data()) {
    (self.code, self.stdout, self.stderr) = (code, stdout, stderr)
  }
}

/// Ce que `ServerSetup` demande à une connexion : les essais s'en font une fausse.
public protocol SSHRunning: Sendable {
  func run(_ command: String, input: Data, limit: Duration) async throws(SSHFailure) -> SSHOutput
}

/// Entoure un texte d'apostrophes : aucun shell n'y interprète plus rien.
public func shellQuote(_ text: String) -> String {
  "'" + text.replacingOccurrences(of: "'", with: "'\\''") + "'"
}

/// Une connexion SSH authentifiée.
public final class SSHLink: SSHRunning {
  public static let outputLimit = 4 << 20
  static let connectLimit = Duration.seconds(12)
  private static let chunk = 32 << 10

  private let channel: any Channel

  private init(channel: any Channel) { self.channel = channel }
  deinit { channel.close(promise: nil) }

  public var isClosed: Bool { !channel.isActive }

  public func close() async { try? await channel.close() }

  /// Relève l'identité du serveur et ce qu'il accepte, sans envoyer aucun secret.
  public static func probe(host: String, port: Int = 22, user: String = "root") async throws(SSHFailure) -> SSHProbe {
    let notes = Notes()
    var open = false
    do {
      let link = try await connect(host, port, user, nil, expecting: nil, notes, limit: connectLimit * 2)
      open = true
      await link.close()
    } catch {
      // L'essai « none » refusé est la réponse attendue.
      guard notes.value.probed else { throw error }
    }
    let seen = notes.value
    guard let fingerprint = seen.fingerprint, let algorithm = seen.algorithm, let banner = seen.banner else { throw .interrupted }
    return SSHProbe(fingerprint: fingerprint, algorithm: algorithm, methods: seen.methods, open: open, banner: banner)
  }

  /// `expecting` : l'empreinte acceptée par l'utilisateur, comparée avant tout envoi de secret.
  public static func open(
    host: String, port: Int = 22, user: String, secret: SSHSecret, expecting fingerprint: String,
    limit: Duration = .seconds(40)
  ) async throws(SSHFailure) -> SSHLink {
    try await connect(host, port, user, secret, expecting: fingerprint, Notes(), limit: limit)
  }

  private static func connect(
    _ host: String, _ port: Int, _ user: String, _ secret: SSHSecret?, expecting: String?, _ notes: Notes, limit: Duration
  ) async throws(SSHFailure) -> SSHLink {
    let loop = MultiThreadedEventLoopGroup.singleton.next()
    let ready = loop.makePromise(of: Void.self)
    let bootstrap = ClientBootstrap(group: loop)
      .connectTimeout(TimeAmount(min(connectLimit, limit)))
      .channelOption(.tcpOption(.tcp_nodelay), value: 1)
      .channelInitializer { channel in
        channel.eventLoop.makeCompletedFuture {
          let configuration = SSHClientConfiguration(
            userAuthDelegate: Login(user: user, secret: secret, notes: notes),
            serverAuthDelegate: HostCheck(expected: expecting, notes: notes))
          try channel.pipeline.syncOperations.addHandlers([
            Greeting(notes: notes),
            NIOSSHHandler(role: .client(configuration), allocator: channel.allocator, inboundChildChannelInitializer: nil),
            Gate(ready: ready, notes: notes),
          ])
        }
      }
    let channel: any Channel
    do {
      channel = try await bootstrap.connect(host: host, port: port).get()
    } catch {
      ready.fail(error)
      if Task.isCancelled { throw .cancelled }
      if case ChannelError.connectTimeout = error { throw .timeout(notice: nil) }
      throw .unreachable("\(error)")
    }
    let deadline = loop.scheduleTask(in: TimeAmount(limit)) {
      notes.edit { $0.failure = $0.failure ?? .timeout(notice: $0.notice) }
      ready.fail(ChannelError.connectTimeout(TimeAmount(limit)))
      channel.close(promise: nil)
    }
    defer { deadline.cancel() }
    do {
      try await withTaskCancellationHandler {
        try await ready.futureResult.get()
      } onCancel: {
        notes.edit { $0.failure = $0.failure ?? .cancelled }
        channel.close(promise: nil)
      }
    } catch {
      channel.close(promise: nil)
      throw Self.failure(error, notes.value)
    }
    return SSHLink(channel: channel)
  }

  private static func failure(_ error: any Error, _ seen: Seen) -> SSHFailure {
    if let known = seen.failure { return known }
    if let ssh = error as? NIOSSHError,
      [.keyExchangeNegotiationFailure, .unsupportedVersion, .unknownPublicKey, .unknownSignature].contains(ssh.type)
    {
      return .incompatible
    }
    return seen.banner == nil ? .notSSH : .interrupted
  }

  // MARK: Canaux

  private func session(
    limit: Duration, _ receive: @escaping @Sendable (SessionEvent) -> Void
  ) async throws(SSHFailure) -> any Channel {
    let channel = channel
    let loop = channel.eventLoop
    do {
      return try await loop.flatSubmit {
        let opened = loop.makePromise(of: (any Channel).self)
        do {
          let ssh = try channel.pipeline.syncOperations.handler(type: NIOSSHHandler.self)
          ssh.createChannel(opened) { child, _ in
            child.setOption(.allowRemoteHalfClosure, value: true).flatMapThrowing {
              try child.pipeline.syncOperations.addHandler(Session(receive: receive))
            }
          }
          let deadline = loop.scheduleTask(in: TimeAmount(limit)) { opened.fail(ChannelError.eof) }
          opened.futureResult.whenComplete { _ in deadline.cancel() }
        } catch {
          opened.fail(error)
        }
        return opened.futureResult
      }.get()
    } catch {
      throw Task.isCancelled ? .cancelled : .interrupted
    }
  }

  public func run(_ command: String, input: Data = Data(), limit: Duration = .seconds(60)) async throws(SSHFailure) -> SSHOutput {
    let (events, sink) = AsyncStream.makeStream(of: SessionEvent.self)
    let child = try await session(limit: limit) { event in
      sink.yield(event)
      if case .closed = event { sink.finish() }
    }
    let expired = Flag()
    let deadline = child.eventLoop.scheduleTask(in: TimeAmount(limit)) {
      expired.raise()
      sink.finish()
      child.close(promise: nil)
    }
    var writer: Task<Void, Never>?
    defer {
      deadline.cancel()
      writer?.cancel()
      child.close(promise: nil)
    }
    child.triggerUserOutboundEvent(SSHChannelRequestEvent.ExecRequest(command: command, wantReply: true), promise: nil)
    var output = SSHOutput(code: nil)
    var tooLarge = false
    var refused = false
    await withTaskCancellationHandler {
      for await event in events {
        switch event {
        case .reply(true): writer = Task { await Self.feed(input, to: child) }
        case .reply(false): refused = true
        case .output(let data): output.stdout.append(data)
        case .error(let data): output.stderr.append(data)
        case .exit(let code): output.code = code
        case .closed: break
        }
        tooLarge = output.stdout.count + output.stderr.count > Self.outputLimit
        if tooLarge || refused { break }
      }
    } onCancel: {
      sink.finish()
      child.close(promise: nil)
    }
    if Task.isCancelled { throw .cancelled }
    if expired.isRaised { throw .timeout(notice: nil) }
    if tooLarge { throw .tooLarge }
    if refused || (output.code == nil && !channel.isActive) { throw .interrupted }
    return output
  }

  /// Un morceau à la fois, chacun attendu : le serveur règle le débit et rien ne s'entasse en mémoire.
  private static func feed(_ input: Data, to child: any Channel) async {
    var start = input.startIndex
    do {
      while start < input.endIndex, !Task.isCancelled {
        let end = input.index(start, offsetBy: chunk, limitedBy: input.endIndex) ?? input.endIndex
        let buffer = child.allocator.buffer(bytes: input[start..<end])
        try await child.writeAndFlush(SSHChannelData(type: .channel, data: .byteBuffer(buffer))).get()
        start = end
      }
      // Un programme peut finir sans tout lire : son code de retour fait foi.
      try await child.close(mode: .output).get()
    } catch {}
  }

  /// Terminal interactif : l'utilisateur y tape lui-même son mot de passe `sudo`.
  public func shell(columns: Int, rows: Int) async throws(SSHFailure) -> SSHShell {
    let (output, bytes) = AsyncStream.makeStream(of: Data.self)
    let (replies, reply) = AsyncStream.makeStream(of: Bool.self)
    let (codes, code) = AsyncStream.makeStream(of: Int.self, bufferingPolicy: .bufferingNewest(1))
    let child = try await session(limit: Self.connectLimit) { event in
      switch event {
      case .output(let data), .error(let data): bytes.yield(data)
      case .reply(let accepted): reply.yield(accepted)
      case .exit(let status): if let status { code.yield(status) }
      case .closed:
        bytes.finish()
        reply.finish()
        code.finish()
      }
    }
    let deadline = child.eventLoop.scheduleTask(in: TimeAmount(Self.connectLimit)) { _ = child.close() }
    defer { deadline.cancel() }
    child.triggerUserOutboundEvent(
      SSHChannelRequestEvent.PseudoTerminalRequest(
        wantReply: true, term: "xterm-256color", terminalCharacterWidth: columns, terminalRowHeight: rows,
        terminalPixelWidth: 0, terminalPixelHeight: 0, terminalModes: SSHTerminalModes([:])), promise: nil)
    child.triggerUserOutboundEvent(SSHChannelRequestEvent.ShellRequest(wantReply: true), promise: nil)
    var accepted = 0
    await withTaskCancellationHandler {
      for await yes in replies {
        guard yes else { break }
        accepted += 1
        if accepted == 2 { break }
      }
    } onCancel: {
      child.close(promise: nil)
    }
    guard accepted == 2 else {
      child.close(promise: nil)
      throw Task.isCancelled ? .cancelled : .interrupted
    }
    return SSHShell(child: child, output: output, code: Task { await codes.first { _ in true } })
  }
}

public final class SSHShell: Sendable {
  /// Sortie brute du terminal, jusqu'à sa fermeture. Un seul lecteur.
  public let output: AsyncStream<Data>
  private let child: any Channel
  private let code: Task<Int?, Never>

  init(child: any Channel, output: AsyncStream<Data>, code: Task<Int?, Never>) {
    (self.child, self.output, self.code) = (child, output, code)
  }

  deinit { child.close(promise: nil) }

  public func send(_ data: Data) async throws(SSHFailure) {
    let buffer = child.allocator.buffer(bytes: data)
    do { try await child.writeAndFlush(SSHChannelData(type: .channel, data: .byteBuffer(buffer))).get() } catch { throw .interrupted }
  }

  public func resize(columns: Int, rows: Int) async throws(SSHFailure) {
    let change = SSHChannelRequestEvent.WindowChangeRequest(
      terminalCharacterWidth: columns, terminalRowHeight: rows, terminalPixelWidth: 0, terminalPixelHeight: 0)
    do { try await child.triggerUserOutboundEvent(change).get() } catch { throw .interrupted }
  }

  /// Attend la fin. `nil` : coupé, ou aucun code donné.
  public func exitCode() async -> Int? { await code.value }

  public func close() { child.close(promise: nil) }
}

// MARK: Rouages

struct Seen {
  var banner: String?
  var fingerprint: String?
  var algorithm: String?
  var methods: SSHMethods = []
  var probed = false
  var notice: String?
  var failure: SSHFailure?
}

/// Ce que la poignée de main a montré, lu depuis l'extérieur de la boucle réseau.
private final class Notes: Sendable {
  private let state = Mutex(Seen())
  var value: Seen { state.withLock { $0 } }
  func edit(_ change: (inout sending Seen) -> Void) { state.withLock { change(&$0) } }
}

private final class Flag: Sendable {
  private let state = Atomic(false)
  var isRaised: Bool { state.load(ordering: .acquiring) }
  func raise() { state.store(true, ordering: .releasing) }
}

/// Note la bannière au passage : sans elle, ce n'est pas un serveur SSH.
private final class Greeting: ChannelInboundHandler {
  typealias InboundIn = ByteBuffer
  typealias InboundOut = ByteBuffer
  private let notes: Notes
  private var text: [UInt8] = []
  private var done = false

  init(notes: Notes) { self.notes = notes }

  func channelRead(context: ChannelHandlerContext, data: NIOAny) {
    if !done {
      text.append(contentsOf: unwrapInboundIn(data).readableBytesView)
      if let banner = bannerLine(text) {
        notes.edit { $0.banner = banner }
        done = true
      }
      done = done || text.count > 8192
    }
    context.fireChannelRead(data)
  }
}

/// La première ligne complète qui commence par « SSH- » : un serveur peut en écrire d'autres avant.
func bannerLine(_ bytes: [UInt8]) -> String? {
  for line in bytes.split(separator: 10, omittingEmptySubsequences: false).dropLast() where line.starts(with: "SSH-".utf8) {
    return String(decoding: line.last == 13 ? line.dropLast() : line, as: UTF8.self)
  }
  return nil
}

private final class HostCheck: NIOSSHClientServerAuthenticationDelegate {
  private let expected: String?
  private let notes: Notes

  init(expected: String?, notes: Notes) { (self.expected, self.notes) = (expected, notes) }

  func validateHostKey(hostKey: NIOSSHPublicKey, validationCompletePromise: EventLoopPromise<Void>) {
    let fields = String(openSSHPublicKey: hostKey).split(separator: " ")
    guard fields.count >= 2, let blob = Data(base64Encoded: String(fields[1])) else {
      return validationCompletePromise.fail(SSHFailure.incompatible)
    }
    let digest = Data(SHA256.hash(data: blob)).base64EncodedString()
    let shown = "SHA256:" + digest.prefix { $0 != "=" }
    let algorithm = String(fields[0])
    notes.edit { [expected] in
      $0.fingerprint = shown
      $0.algorithm = algorithm
      if let expected, expected != shown { $0.failure = .hostKeyChanged(shown: shown) }
    }
    if let expected, expected != shown {
      validationCompletePromise.fail(SSHFailure.hostKeyChanged(shown: shown))
    } else {
      validationCompletePromise.succeed(())
    }
  }
}

/// « none » d'abord, pour apprendre ce que le serveur accepte, puis le secret une seule fois.
private final class Login: NIOSSHClientUserAuthenticationDelegate {
  private let user: String
  private let secret: SSHSecret?
  private let notes: Notes
  private var step = 0

  /// `secret` à `nil` : simple relevé.
  init(user: String, secret: SSHSecret?, notes: Notes) { (self.user, self.secret, self.notes) = (user, secret, notes) }

  func nextAuthenticationType(
    availableMethods: NIOSSHAvailableUserAuthenticationMethods,
    nextChallengePromise: EventLoopPromise<NIOSSHUserAuthenticationOffer?>
  ) {
    step += 1
    var methods: SSHMethods = []
    if availableMethods.contains(.password) { methods.insert(.password) }
    if availableMethods.contains(.publicKey) { methods.insert(.publicKey) }
    var offer: NIOSSHUserAuthenticationOffer.Offer?
    if step == 1 {
      offer = NIOSSHUserAuthenticationOffer.Offer.none
    } else if step == 2 {
      notes.edit { [methods, secret] in
        $0.methods = methods
        $0.probed = secret == nil
      }
      switch secret {
      case .password(let password) where methods.contains(.password):
        offer = .password(.init(password: password))
      case .key(let key) where methods.contains(.publicKey):
        offer = .privateKey(.init(privateKey: NIOSSHPrivateKey(ed25519Key: key.key)))
      default: break
      }
    }
    if let offer {
      nextChallengePromise.succeed(NIOSSHUserAuthenticationOffer(username: user, serviceName: "ssh-connection", offer: offer))
    } else {
      // Rendre `nil` laisserait la connexion en l'air : on échoue en disant ce qui reste.
      notes.edit { [methods] in $0.failure = .refused(remaining: methods) }
      nextChallengePromise.fail(SSHFailure.refused(remaining: methods))
    }
  }
}

private final class Gate: ChannelInboundHandler {
  typealias InboundIn = Any
  private let ready: EventLoopPromise<Void>
  private let notes: Notes

  init(ready: EventLoopPromise<Void>, notes: Notes) { (self.ready, self.notes) = (ready, notes) }

  func userInboundEventTriggered(context: ChannelHandlerContext, event: Any) {
    if event is UserAuthSuccessEvent { ready.succeed(()) }
    if let banner = event as? NIOUserAuthBannerEvent {
      let message = String(banner.message.prefix(1000))
      notes.edit { $0.notice = message }
    }
    context.fireUserInboundEventTriggered(event)
  }

  func errorCaught(context: ChannelHandlerContext, error: any Error) {
    ready.fail(error)
    context.close(promise: nil)
  }

  func channelInactive(context: ChannelHandlerContext) {
    ready.fail(ChannelError.eof)
    context.fireChannelInactive()
  }

  func handlerRemoved(context: ChannelHandlerContext) { ready.fail(ChannelError.eof) }
}

private enum SessionEvent: Sendable {
  case reply(Bool)
  case output(Data)
  case error(Data)
  case exit(Int?)
  case closed
}

private final class Session: ChannelInboundHandler {
  typealias InboundIn = SSHChannelData
  private let receive: @Sendable (SessionEvent) -> Void

  init(receive: @escaping @Sendable (SessionEvent) -> Void) { self.receive = receive }

  func channelRead(context: ChannelHandlerContext, data: NIOAny) {
    let data = unwrapInboundIn(data)
    guard case .byteBuffer(let buffer) = data.data else { return }
    let bytes = Data(buffer.readableBytesView)
    receive(data.type == .stdErr ? .error(bytes) : .output(bytes))
  }

  func userInboundEventTriggered(context: ChannelHandlerContext, event: Any) {
    switch event {
    case let status as SSHChannelRequestEvent.ExitStatus: receive(.exit(status.exitStatus))
    case is SSHChannelRequestEvent.ExitSignal: receive(.exit(nil))
    case is ChannelSuccessEvent: receive(.reply(true))
    case is ChannelFailureEvent: receive(.reply(false))
    default: context.fireUserInboundEventTriggered(event)
    }
  }

  func errorCaught(context: ChannelHandlerContext, error: any Error) { context.close(promise: nil) }

  func channelInactive(context: ChannelHandlerContext) {
    receive(.closed)
    context.fireChannelInactive()
  }
}

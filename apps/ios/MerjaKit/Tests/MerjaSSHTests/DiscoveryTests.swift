import Foundation
import MerjaKit
import NIOCore
import NIOPosix
import Synchronization
import Testing

@testable import MerjaSSH

struct DiscoveryTests {
  @Test func theRangeExcludesItsEndsAndOurselves() {
    let home = LocalScan.addresses(address: "192.168.1.20", mask: "255.255.255.0")
    #expect(home.count == 253 && home.first == "192.168.1.1" && home.last == "192.168.1.254")
    #expect(!home.contains("192.168.1.20"))
    // Un /16 est réduit au /22 autour de nous : 1022 adresses, moins la nôtre.
    let wide = LocalScan.addresses(address: "10.0.6.9", mask: "255.255.0.0")
    #expect(wide.count == LocalScan.most - 1 && wide.first == "10.0.4.1" && wide.last == "10.0.7.254")
    for mask in ["255.255.255.255", "255.255.255.254", "255.0.255.0", "n'importe"] {
      #expect(LocalScan.addresses(address: "192.168.1.20", mask: mask).isEmpty, "\(mask)")
    }
    #expect(LocalScan.addresses(address: "1.2.3", mask: "255.255.255.0").isEmpty)
  }

  @Test func theScanGivesWhatAnswersWithABanner() async {
    let running = Mutex((now: 0, most: 0))
    let knock: PortKnock = { address, port in
      running.withLock { $0 = ($0.now + 1, max($0.most, $0.now + 1)) }
      try? await Task.sleep(for: .milliseconds(1))
      running.withLock { $0.now -= 1 }
      if address == "10.0.4.7" { return PortAnswer(banner: "SSH-2.0-OpenSSH_9.6p1 Ubuntu") }
      return address == "10.0.4.8" ? PortAnswer(banner: nil) : nil
    }
    var found: [Machine] = []
    for await machine in LocalScan.machines(address: "10.0.6.9", mask: "255.255.0.0", knock: knock) { found.append(machine) }
    #expect(found == [Machine(address: "10.0.4.7", banner: "SSH-2.0-OpenSSH_9.6p1 Ubuntu", kind: .linux)])
    #expect(running.withLock { $0.most } <= 64)
  }

  @Test func tailnetNamesKeepOnlyTailscaleAddressesOnce() async {
    let addresses = ["vps": "100.64.0.1", "server": "100.64.0.1", "nas": "192.168.1.2", "pi": "100.64.0.2"]
    var found: [Machine] = []
    let stream = TailnetNames.machines(
      resolve: { addresses[$0].map { [$0] } ?? [] },
      knock: { address, _ in address == "100.64.0.2" ? nil : PortAnswer(banner: nil) })
    for await machine in stream { found.append(machine) }
    #expect(found.map(\.address) == ["100.64.0.1"] && found[0].kind == .unknown)
  }

  @Test func aRealPortIsHeardWithoutBeingSpokenTo() async throws {
    let received = Count()
    let server = try await ServerBootstrap(group: MultiThreadedEventLoopGroup.singleton)
      .childChannelInitializer { channel in
        channel.eventLoop.makeCompletedFuture {
          try channel.pipeline.syncOperations.addHandler(Talker(received: received))
        }
      }
      .bind(host: "127.0.0.1", port: 0).get()
    let port = server.localAddress!.port!
    #expect(await Knock.ssh("127.0.0.1", port) == PortAnswer(banner: "SSH-2.0-Essai Debian"))
    try await server.close().get()
    #expect(await Knock.ssh("127.0.0.1", port) == nil)
    #expect(received.value.withLock { $0 } == 0)
  }

  private final class Count: Sendable {
    let value = Mutex(0)
  }

  private final class Talker: ChannelInboundHandler {
    typealias InboundIn = ByteBuffer
    private let received: Count
    init(received: Count) { self.received = received }

    func channelActive(context: ChannelHandlerContext) {
      context.writeAndFlush(NIOAny(context.channel.allocator.buffer(string: "Bienvenue\r\nSSH-2.0-Essai Debian\r\n")), promise: nil)
    }

    func channelRead(context: ChannelHandlerContext, data: NIOAny) {
      let size = unwrapInboundIn(data).readableBytes
      received.value.withLock { $0 += size }
    }
  }
}

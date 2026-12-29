import Foundation
import MerjaKit
import MerjaSSH
import Observation
import SwiftTerm

/// Un terminal SSH sur le serveur que l'on configure. La commande y est écrite sans être lancée.
@Observable final class ShellLink: TerminalLinking {
  enum State: Equatable {
    case opening, live, ended
    case lost(Failure)
  }

  private enum Order {
    case keys(Data)
    case size(Int, Int)
  }

  private(set) var state = State.opening
  private(set) var authPage: URL?
  var title = ""

  @ObservationIgnored weak var view: TerminalView?
  @ObservationIgnored private let connection: (any SetupLink)?
  @ObservationIgnored private let command: String
  @ObservationIgnored private var size: (columns: Int, rows: Int)?
  @ObservationIgnored private var outbox: AsyncStream<Order>.Continuation?

  init(_ connection: (any SetupLink)?, command: String) { (self.connection, self.command) = (connection, command) }

  /// Vit aussi longtemps que l'écran.
  func run() async {
    while size == nil, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(30)) }
    guard let size else { return }
    guard let connection else {
      state = .lost(Failure("ssh_interrupted"))
      return
    }
    do throws(SSHFailure) {
      let shell = try await connection.shell(columns: size.columns, rows: size.rows)
      state = .live
      let (orders, outbox) = AsyncStream.makeStream(of: Order.self)
      self.outbox = outbox
      // Une seule file d'envoi : l'ordre des frappes est celui des doigts.
      let sender = Task {
        for await order in orders {
          switch order {
          case .keys(let data): try? await shell.send(data)
          case .size(let columns, let rows): try? await shell.resize(columns: columns, rows: rows)
          }
        }
      }
      // Laisser l'invite s'afficher. Aucun retour à la ligne : c'est l'utilisateur qui lance.
      let writer = Task {
        try? await Task.sleep(for: .milliseconds(700))
        guard !Task.isCancelled else { return }
        self.type(Array(command.utf8))
        _ = view?.becomeFirstResponder()
      }
      defer {
        writer.cancel()
        self.outbox = nil
        outbox.finish()
        sender.cancel()
        shell.close()
      }
      var heard = ""
      for await data in shell.output {
        view?.feed(byteArray: ArraySlice([UInt8](data)))
        heard = String((heard + String(decoding: data, as: UTF8.self)).suffix(4000))
        if let page = TailscaleLogin.page(in: heard) { authPage = page }
      }
      state = .ended
    } catch {
      state = .lost(Failure(ssh: error))
    }
  }

  func type(_ bytes: [UInt8]) { outbox?.yield(.keys(Data(bytes))) }

  func resized(_ columns: Int, _ rows: Int) {
    guard columns > 1, rows > 1, size?.columns != columns || size?.rows != rows else { return }
    size = (columns, rows)
    outbox?.yield(.size(columns, rows))
  }

  /// Un terminal SSH ne s'annonce pas ses couleurs.
  func sendTheme() {}
}

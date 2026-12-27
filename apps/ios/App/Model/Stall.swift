#if DEBUG && targetEnvironment(simulator)
import Darwin
import Foundation

/// Dans les essais seulement : quand le fil qui dessine l'écran se bloque plus d'une seconde et demie, sa pile
/// est notée. Un essai qui échoue dit ainsi si l'app attendait, et derrière quel appel. `try.sh` garde le fichier.
nonisolated enum Stall {
  private static let path = "/tmp/merja-fil-principal.log"
  private static let depth = 90

  @MainActor static func watch() {
    guard ProcessInfo.processInfo.environment["MERJA_TRY"] != nil else { return }
    // Xcode fait recopier les journaux de l'app dans un tuyau. Plein, il la bloque à chaque ligne : 18 % des
    // blocages mesurés. `log show` garde les mêmes lignes.
    let hole = open("/dev/null", O_WRONLY)
    if hole >= 0 { dup2(hole, STDERR_FILENO) }
    let thread = pthread_mach_thread_np(pthread_self())
    let high = UInt(bitPattern: pthread_get_stackaddr_np(pthread_self()))
    let low = high - UInt(pthread_get_stacksize_np(pthread_self()))
    note("ouverture")
    Thread.detachNewThread {
      let room = UnsafeMutablePointer<UInt>.allocate(capacity: depth)
      while true {
        let from = DispatchTime.now().uptimeNanoseconds
        let spent = { (DispatchTime.now().uptimeNanoseconds - from) / 1_000_000 }
        let done = DispatchSemaphore(value: 0)
        DispatchQueue.main.async { done.signal() }
        var taken = 0
        while done.wait(timeout: .now() + 1.5) == .timedOut {
          guard taken < 4 else { continue }
          taken += 1
          let count = stack(of: thread, from: low, to: high, into: room)
          note("bloqué depuis \(spent()) ms\n" + (0..<count).map { "    \(name(room[$0]))" }.joined(separator: "\n"))
        }
        if taken > 0 { note("libre après \(spent()) ms") }
        Thread.sleep(forTimeInterval: 0.2)
      }
    }
  }

  private static func note(_ text: String) {
    if !FileManager.default.fileExists(atPath: path) { _ = FileManager.default.createFile(atPath: path, contents: nil) }
    guard let file = FileHandle(forWritingAtPath: path) else { return }
    _ = try? file.seekToEnd()
    try? file.write(contentsOf: Data("\(Date.now.formatted(.iso8601.time(includingFractionalSeconds: true))) \(text)\n".utf8))
    try? file.close()
  }

  /// Rien ne doit allouer tant que le fil est suspendu : il tient peut-être le verrou de la mémoire.
  private static func stack(of thread: thread_t, from low: UInt, to high: UInt, into room: UnsafeMutablePointer<UInt>) -> Int {
    var state = arm_thread_state64_t()
    var size = mach_msg_type_number_t(MemoryLayout<arm_thread_state64_t>.size / MemoryLayout<UInt32>.size)
    guard thread_suspend(thread) == KERN_SUCCESS else { return 0 }
    defer { thread_resume(thread) }
    let read = withUnsafeMutablePointer(to: &state) { pointer in
      pointer.withMemoryRebound(to: natural_t.self, capacity: Int(size)) { thread_get_state(thread, thread_state_flavor_t(ARM_THREAD_STATE64), $0, &size) }
    }
    guard read == KERN_SUCCESS else { return 0 }
    (room[0], room[1]) = (UInt(state.__pc), UInt(state.__lr))
    var (count, frame) = (2, UInt(state.__fp))
    while count < depth, frame >= low, frame + 16 <= high, frame % 8 == 0, let here = UnsafePointer<UInt>(bitPattern: frame) {
      room[count] = here[1] & 0x0000_000f_ffff_ffff
      count += 1
      guard here[0] > frame else { break }
      frame = here[0]
    }
    return count
  }

  private static func name(_ address: UInt) -> String {
    var info = Dl_info()
    guard let pointer = UnsafeRawPointer(bitPattern: address), dladdr(pointer, &info) != 0 else { return "?" }
    let image = info.dli_fname.flatMap { String(cString: $0).split(separator: "/").last } ?? "?"
    return "\(image) \(info.dli_sname.map { String(cString: $0) }?.prefix(140) ?? "?")"
  }
}
#endif

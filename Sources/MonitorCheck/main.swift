// Integration check against real processes: run through test.sh, which builds .build/fixture.
// The fixture is copied next to this package (under ~/Downloads) so "Stop and delete" is allowed.
import Foundation
import MonitorCore
import Probe

func fail(_ s: String) -> Never { print("FAIL:", s); exit(1) }

guard let native = nativeSnapshot() else { fail("sysctl process list unavailable") }
let sockets = nativeListeners(native), reference = lsofListeners()
print("libproc", sockets as Any, "lsof", reference as Any)
if let sockets, let reference {
    for pid in Set(sockets.keys).union(reference.keys).sorted() where sockets[pid] != reference[pid] {
        print("listener difference", pid, sockets[pid] ?? [], reference[pid] ?? [])
    }
}
guard let baseline = try? psSnapshot() else { fail("/bin/ps unavailable") }
let current = Dictionary(uniqueKeysWithValues: native.map { ($0.pid, $0) })
let previous = Dictionary(uniqueKeysWithValues: baseline.map { ($0.pid, $0) })
print("snapshot only", Set(current.keys).subtracting(previous.keys).count,
      "ps only", Set(previous.keys).subtracting(current.keys).count)
var mismatches = 0
for row in native {
    guard let old = previous[row.pid], row.mine || old.mine else { continue }
    if row.parent != old.parent || row.uid != old.uid || row.path != old.path {
        mismatches += 1
        print("mismatch", row.pid, row.parent, old.parent, row.uid, old.uid, row.path, old.path)
    }
}
print("own mismatches", mismatches)
if CommandLine.arguments.contains("--compare") { exit(0) }

let url = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("monitor-test-" + UUID().uuidString)
try FileManager.default.copyItem(at: URL(fileURLWithPath: ".build/fixture"), to: url)
defer { try? FileManager.default.removeItem(at: url) }

let sampler = Sampler()
for action in [Action.stop, .force, .trash] {
    let child = Process()
    child.executableURL = url
    try child.run()
    defer { if child.isRunning { child.terminate() } }
    try await Task.sleep(for: .milliseconds(300))

    _ = try sampler.scan(Rules())
    try await Task.sleep(for: .milliseconds(500))
    let scan = try sampler.scan(Rules())
    guard let i = scan.items.first(where: { $0.pid == child.processIdentifier }) else { fail("fixture not flagged") }
    guard i.reasons.contains(.unverifiedDownload) else { fail("reasons \(i.reasons)") }
    guard i.cpu < 5 else { fail("sleeping fixture shows \(i.cpu)% CPU") }
    guard scan.history[i.id]?.count == 2 else { fail("history") }
    guard !scan.items.contains(where: { $0.signer?.apple == true || codeSignature(of: $0.pid)?.apple == true }) else { fail("Apple process listed") }
    guard scan.system.memoryTotal > 0, scan.system.cpu != nil else { fail("system sample") }
    guard i.controllable, i.isLive, i.trashURL == url else { fail("target \(i.trashURL as Any) vs \(url)") }

    try await perform(Request(i, action))
    guard !i.isLive, isGone(i.pid, i.start) == 1 else { fail("still running after \(action)") }
    guard FileManager.default.fileExists(atPath: url.path) == (action != .trash) else { fail("trash \(action)") }
    print(action, "OK", "· CPU \(String(format: "%.1f", i.cpu))% · RAM \(String(format: "%.1f", i.ram)) MB")
}
print("Hệ thống OK")

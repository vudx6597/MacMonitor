// Integration check against real processes: run through test.sh, which builds .build/fixture.
// The fixture is copied next to this package (under ~/Downloads) so "Stop and delete" is allowed.
import Foundation
import MonitorCore
import Probe

func fail(_ s: String) -> Never { print("FAIL:", s); exit(1) }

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

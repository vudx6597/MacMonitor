import AppKit
import Probe

public enum Action: String, Sendable {
    case stop, force, trash
    public var title: String {
        switch self {
        case .stop: L("Dừng")
        case .force: L("Buộc dừng")
        case .trash: L("Dừng và xoá")
        }
    }
}

public struct Request: Identifiable, Sendable {
    public let id = UUID(), item: Item, action: Action
    /// True after a normal stop timed out and the user agreed to force it.
    public let escalated: Bool
    public let file: URL?, identity: String?

    public init(_ item: Item, _ action: Action, escalated: Bool = false) {
        self.item = item; self.action = action; self.escalated = escalated
        file = action == .trash ? item.trashURL : nil
        identity = action == .trash ? item.trashIdentity.map { "\($0.device)-\($0.inode)" } : nil
    }

    public var forceful: Bool { action == .force || escalated }
    public var title: String {
        guard escalated else { return action.title }
        return action == .trash ? L("Buộc dừng và xoá") : L("Buộc dừng")
    }
}

/// A normal stop was sent but the process did not exit in time.
public struct StillRunning: LocalizedError {
    public let request: Request
    public let seconds: Int
    public var errorDescription: String? { String(format: L("%@ chưa thoát sau %d giây."), request.item.name, seconds) }
}

public func perform(_ r: Request) async throws {
    let i = r.item
    guard i.controllable, i.isLive else { throw Failure(L("Tiến trình đã thay đổi hoặc được bảo vệ.")) }
    if r.action == .trash {
        guard let f = r.file, i.resolveTrashTarget() == f, i.trashIdentity?.matches(f.path) == true else {
            throw Failure(L("Không xác minh được tệp."))
        }
    }
    // Apps get a normal quit (like ⌘Q) so they can ask to save; everything else gets a signal.
    let sent = await MainActor.run {
        guard !r.forceful, let app = NSRunningApplication(processIdentifier: i.pid),
              app.activationPolicy != .prohibited, i.isLive else { return false }
        return app.terminate()
    }
    if !sent {
        guard i.isLive else { throw Failure(L("Tiến trình đã thay đổi hoặc được bảo vệ.")) }
        guard kill(i.pid, r.forceful ? SIGKILL : SIGTERM) == 0 else { throw Failure(String(cString: strerror(errno))) }
    }
    let seconds = r.forceful ? 3 : 8
    let deadline = Date().addingTimeInterval(TimeInterval(seconds))
    while isGone(i.pid, i.start) == 0 {
        guard Date() < deadline else {
            if r.forceful { throw Failure(String(format: L("PID %d vẫn chạy sau khi buộc dừng."), Int(i.pid))) }
            throw StillRunning(request: r, seconds: seconds)
        }
        try await Task.sleep(for: .milliseconds(100))
    }
    if let f = r.file {
        let rows = try snapshot()
        guard !rows.contains(where: { $0.path == f.path || $0.path.hasPrefix(f.path + "/") }),
              i.resolveTrashTarget() == f, i.trashIdentity?.matches(f.path) == true else {
            throw Failure(L("Tệp đã thay đổi hoặc vẫn đang được sử dụng. Chưa xoá."))
        }
        try FileManager.default.trashItem(at: f, resultingItemURL: nil)
    }
}

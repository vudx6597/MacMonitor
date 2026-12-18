import AppKit

/// Root commands go through macOS's own password dialog, run inside this process by one
/// NSAppleScript that stays alive: macOS then remembers the password for a few minutes, where
/// a new osascript process each time asked again for every action.
@MainActor private enum Elevator {
    static let script: NSAppleScript? = {
        let s = NSAppleScript(source: "on runcommand(c)\ndo shell script c with administrator privileges\nend runcommand")
        var error: NSDictionary?
        return s?.compileAndReturnError(&error) == true ? s : nil
    }()

    static func run(_ command: String) throws {
        guard let script else { throw Failure(L("Không chạy được lệnh quản trị.")) }
        func code(_ s: String) -> UInt32 { s.utf8.reduce(0) { $0 << 8 | UInt32($1) } }
        // Calls the handler with the command as data, so it is never pasted into script source.
        let event = NSAppleEventDescriptor(eventClass: code("ascr"), eventID: code("psbr"),
                                           targetDescriptor: .currentProcess(), returnID: -1, transactionID: 0)
        event.setDescriptor(NSAppleEventDescriptor(string: "runcommand"), forKeyword: code("snam"))
        let arguments = NSAppleEventDescriptor.list()
        arguments.insert(NSAppleEventDescriptor(string: command), at: 0)
        event.setDescriptor(arguments, forKeyword: code("----"))
        var error: NSDictionary?
        script.executeAppleEvent(event, error: &error)
        guard let error else { return }
        if error[NSAppleScript.errorNumber] as? Int == -128 { throw Cancelled() }
        throw Failure((error[NSAppleScript.errorMessage] as? String) ?? L("Không chạy được lệnh quản trị."))
    }
}

/// Runs fixed shell commands as root after macOS's own password dialog.
/// Every value inside `command` must already be quoted with `shellQuote` or validated.
func runAsAdministrator(_ command: String) async throws {
    try await MainActor.run { try Elevator.run(command) }
}

/// Optional sudo rule that lets this user run exactly /usr/sbin/purge without a password,
/// so cleaning memory from the menu bar does not ask every time. Nothing else is allowed.
public enum QuickPurge {
    // BoltScope must still detect and revoke rules installed under the original app name.
    static let file = "/etc/sudoers.d/macmonitor-purge"

    public static var enabled: Bool { FileManager.default.fileExists(atPath: file) }

    /// With `purgeNow`, the same password prompt also runs purge once.
    public static func enable(purgeNow: Bool = false) async throws {
        let user = NSUserName()
        guard user.range(of: #"^[A-Za-z0-9._-]+$"#, options: .regularExpression) != nil else {
            throw Failure(L("Không chạy được lệnh quản trị."))
        }
        let rule = shellQuote(user + " ALL=(root) NOPASSWD: /usr/sbin/purge")
        // visudo checks the rule before it is installed; a broken sudoers file would lock sudo out.
        try await runAsAdministrator("""
            t=$(/usr/bin/mktemp) && printf '%s\\n' \(rule) > "$t" && /usr/sbin/visudo -cqf "$t" && \
            /usr/bin/install -m 0440 -o root -g wheel "$t" \(file); r=$?; /bin/rm -f "$t"; \
            [ $r -eq 0 ] || exit $r; \(purgeNow ? "/usr/sbin/purge" : "true")
            """)
    }

    public static func disable() async throws {
        try await runAsAdministrator("/bin/rm -f " + file)
    }

    /// True when sudo ran purge without asking.
    static func run() -> Bool {
        guard enabled, let r = try? MonitorCore.run("/usr/bin/sudo", ["-n", "/usr/sbin/purge"]) else { return false }
        return r.status == 0
    }
}

/// Drops the file cache (inactive memory) with `purge`, which needs root.
public func purgeDiskCache() async throws {
    if await Task.detached(priority: .userInitiated, operation: { QuickPurge.run() }).value { return }
    try await runAsAdministrator("/usr/sbin/purge")
}

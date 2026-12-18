import Foundation

let launchDirectories = [home + "/Library/LaunchAgents", "/Library/LaunchAgents", "/Library/LaunchDaemons"]

/// Maps executable paths started by launchd (LaunchAgents/LaunchDaemons) to their plist.
/// Login Items registered through System Settings are not readable without root.
public func autostartEntries() -> [String: String] {
    var map = [String: String]()
    for dir in launchDirectories {
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: dir) else { continue }
        for name in names where name.hasSuffix(".plist") {
            let file = dir + "/" + name
            guard let data = FileManager.default.contents(atPath: file),
                  let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
                  let program = plist["Program"] as? String ?? (plist["ProgramArguments"] as? [String])?.first,
                  program.hasPrefix("/") else { continue }
            map[program] = file
            map[URL(fileURLWithPath: program).resolvingSymlinksInPath().path] = file
        }
    }
    return map
}

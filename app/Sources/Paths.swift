// Where the files are, and the helpers every part uses.

import Foundation

enum Paths {
    static let home = FileManager.default.homeDirectoryForCurrentUser
    static let support = home.appendingPathComponent("Library/Application Support/touchbar-layers", isDirectory: true)
    static let activity = support.appendingPathComponent("activity")
    static let location = support.appendingPathComponent("location.json")
    static let quotaDir = home.appendingPathComponent("Library/Caches/touchbar-layers", isDirectory: true)
    static let quota = quotaDir.appendingPathComponent("quota.json")
    static let weather = quotaDir.appendingPathComponent("monitor.json")
}

func log(_ s: String) {
    FileHandle.standardError.write("\(ISO8601DateFormatter().string(from: Date())) \(s)\n".data(using: .utf8)!)
}

// Restarts the background collector: it polls right away.
func refreshQuota() {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/bin/launchctl")
    p.arguments = ["kickstart", "-k", "gui/\(getuid())/com.touchbarlayers.quota"]
    try? p.run()
    log("refreshQuota requested")
}

import Foundation
import Testing
@testable import NotchUsageCore

@Suite("ClaudeCodeLogin")
struct ClaudeCodeLoginTests {
    let end = Date.iso("2026-11-28T12:56:57Z")

    @Test func warnsOneWeekAhead() {
        #expect(!ClaudeCodeLogin.endsSoon(nil, now: end))
        #expect(!ClaudeCodeLogin.endsSoon(end, now: end.addingTimeInterval(-7 * 86_400 - 1)))
        #expect(ClaudeCodeLogin.endsSoon(end, now: end.addingTimeInterval(-7 * 86_400 + 1)))
        // Passée : le jeton d'accès en cours sert encore quelques heures, l'avis reste.
        #expect(ClaudeCodeLogin.endsSoon(end, now: end.addingTimeInterval(3600)))
    }

    @Test func scriptRunsAuthLoginWithQuotedPaths() {
        let script = ClaudeCodeLogin.terminalScript(binary: "/Users/o'brien/.local/bin/claude", closingMessage: "Done; it's safe")
        #expect(script.hasPrefix("#!/bin/zsh -l\n"))
        #expect(script.contains(#"'/Users/o'\''brien/.local/bin/claude' auth login"#))
        #expect(script.contains(#"echo 'Done; it'\''s safe'"#))
    }

    /// Le script tourne vraiment dans zsh : chemin à apostrophe et espace compris, arguments transmis tels quels.
    @Test func scriptRunsInZsh() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("login test o'brien \(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let binary = dir.appendingPathComponent("claude")
        try "#!/bin/sh\necho \"args: $*\"\n".write(to: binary, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: binary.path)
        let script = dir.appendingPathComponent("login.command")
        try ClaudeCodeLogin.terminalScript(binary: binary.path, closingMessage: "It's done").write(to: script, atomically: true, encoding: .utf8)

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/zsh")
        process.arguments = ["-f", script.path]   // -f : sans les fichiers de démarrage de l'utilisateur
        process.environment = ["TERM": "dumb", "PATH": "/usr/bin:/bin"]
        let pipe = Pipe()
        process.standardOutput = pipe
        try process.run()
        process.waitUntilExit()
        let output = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        #expect(process.terminationStatus == 0)
        #expect(output.contains("args: auth login"))
        #expect(output.contains("It's done"))
    }
}

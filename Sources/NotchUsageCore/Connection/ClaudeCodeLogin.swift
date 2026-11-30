import Foundation

/// Login de Claude Code : il dure quelques mois, puis Claude Code se déconnecte (`loginEnded: "time_limit"`) et il
/// faut se reconnecter avec `claude auth login`. L'app prévient une semaine avant et ouvre cette commande.
public enum ClaudeCodeLogin {
    public static let warningWindow: TimeInterval = 7 * 24 * 3600

    /// Vrai quand la fin du login approche ou est passée (le jeton d'accès en cours peut encore servir).
    public static func endsSoon(_ end: Date?, now: Date) -> Bool {
        guard let end else { return false }
        return end.timeIntervalSince(now) < warningWindow
    }

    /// Script `.command` ouvert dans le Terminal : un shell de connexion, pour le `PATH` d'un `claude` installé par
    /// npm ou bun. Le chemin et le message sont cités pour le shell.
    public static func terminalScript(binary: String, closingMessage: String) -> String {
        """
        #!/bin/zsh -l
        clear
        \(shellQuoted(binary)) auth login
        echo
        echo \(shellQuoted(closingMessage))

        """
    }

    static func shellQuoted(_ s: String) -> String {
        "'" + s.replacingOccurrences(of: "'", with: #"'\''"#) + "'"
    }
}

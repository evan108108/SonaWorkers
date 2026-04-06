import Foundation
import SwiftTerm

/// Configuration for SonaWorkers.
///
/// All settings can be overridden via environment variables.
/// Defaults are sensible for most Claude Code setups.
struct Config {
    /// Path to the Claude Code binary. Resolved from PATH if not set.
    static var claudeBinary: String {
        if let env = ProcessInfo.processInfo.environment["SONA_CLAUDE_BINARY"] {
            return env
        }
        // Try common locations
        let candidates = [
            "\(homeDir)/.local/bin/claude",
            "/opt/homebrew/bin/claude",
            "/usr/local/bin/claude",
        ]
        for path in candidates {
            if FileManager.default.isExecutableFile(atPath: path) {
                return path
            }
        }
        return "claude" // fall back to PATH resolution
    }

    /// Working directory for Claude sessions
    static var workingDirectory: String {
        ProcessInfo.processInfo.environment["SONA_WORKING_DIR"] ?? homeDir
    }

    /// Channel MCP server name (must match .mcp.json config)
    static var channelServer: String? {
        ProcessInfo.processInfo.environment["SONA_CHANNEL_SERVER"]
    }

    /// Health polling endpoint (Convex HTTP API)
    static var healthEndpoint: String? {
        ProcessInfo.processInfo.environment["SONA_HEALTH_ENDPOINT"]
    }

    /// Number of workers to start on launch
    static var initialWorkerCount: Int {
        if let env = ProcessInfo.processInfo.environment["SONA_WORKER_COUNT"],
           let count = Int(env), count > 0 {
            return count
        }
        return 2
    }

    /// Whether to skip permission prompts
    static var skipPermissions: Bool {
        ProcessInfo.processInfo.environment["SONA_SKIP_PERMISSIONS"] != "0"
    }

    /// Extra environment variables to pass to worker sessions (KEY=VALUE format)
    static var extraEnv: [String] {
        guard let env = ProcessInfo.processInfo.environment["SONA_EXTRA_ENV"] else { return [] }
        return env.components(separatedBy: ",").filter { !$0.isEmpty }
    }

    /// Auto-compact context window size
    static var autoCompactWindow: String? {
        ProcessInfo.processInfo.environment["CLAUDE_CODE_AUTO_COMPACT_WINDOW"]
    }

    // MARK: - Helpers

    static var homeDir: String {
        ProcessInfo.processInfo.environment["HOME"] ?? NSHomeDirectory()
    }

    /// Build the full argument list for claude
    static func buildArgs() -> [String] {
        var args: [String] = []
        if skipPermissions {
            args.append("--dangerously-skip-permissions")
        }
        if let channel = channelServer {
            args.append(contentsOf: ["--dangerously-load-development-channels", "server:\(channel)"])
        }
        return args
    }

    /// Build the environment for worker processes
    static func buildEnvironment(workerId: String) -> [String] {
        var env = Terminal.getEnvironmentVariables(termName: "xterm-256color")

        // PATH — ensure common binary locations are included
        let commonPaths = [
            "\(homeDir)/.local/bin",
            "/opt/homebrew/bin",
            "/usr/local/bin",
            "/usr/bin",
            "/bin",
            "/usr/sbin",
            "/sbin",
        ]
        let currentPath = ProcessInfo.processInfo.environment["PATH"] ?? commonPaths.joined(separator: ":")
        let mergedPath = commonPaths.filter { !currentPath.contains($0) }.joined(separator: ":")
        env.append("PATH=\(mergedPath.isEmpty ? currentPath : "\(mergedPath):\(currentPath)")")

        env.append("HOME=\(homeDir)")
        env.append("WORKER_ID=\(workerId)")

        if let window = autoCompactWindow {
            env.append("CLAUDE_CODE_AUTO_COMPACT_WINDOW=\(window)")
        }

        for extra in extraEnv {
            env.append(extra)
        }

        return env
    }
}

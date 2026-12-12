import Foundation

/// Serializes reads and atomic writes for configuration and workspace order.
public final class PersistedState {
    /// Shared singleton for production use. Tests inject a temp directory via the
    /// `directory` initializer.
    public static let shared = PersistedState()

    private let queue: DispatchQueue
    private let directory: String
    private let configFile: String
    private let orderFile: String

    // MARK: - Initialization

    /// Production initializer — mirrors the former ConfigStore/ConfigManager/OrderManager
    /// directory (`~/.config/aerospace-invader`) and labels the queue for the combined module.
    static var defaultDirectory: String { NSHomeDirectory() + "/.config/aerospace-invader" }

    private init() {
        self.directory = Self.defaultDirectory
        self.configFile = directory + "/config.json"
        self.orderFile = directory + "/order.json"
        self.queue = DispatchQueue(label: "com.aerospace-invader.persisted")
        ensureDirectory(context: "PersistedState")
    }

    /// Test initializer — inject any directory so tests never touch the real home.
    public init(directory: String) {
        self.directory = directory
        self.configFile = directory + "/config.json"
        self.orderFile = directory + "/order.json"
        self.queue = DispatchQueue(label: "com.aerospace-invader.persisted.\(UUID().uuidString)")
        ensureDirectory(context: "PersistedState")
    }

    /// Test initializer — inject an explicit order file path (mirrors OrderManager(orderFile:)).
    public init(orderFile: String) {
        let dir = (orderFile as NSString).deletingLastPathComponent
        self.directory = dir
        self.configFile = dir + "/config.json"
        self.orderFile = orderFile
        self.queue = DispatchQueue(label: "com.aerospace-invader.persisted.\(UUID().uuidString)")
        ensureDirectory(context: "PersistedState")
    }

    // MARK: - Directory

    private func ensureDirectory(context: String) {
        do {
            try FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
        } catch {
            fputs("\(context): failed to create config dir — \(error.localizedDescription)\n", stderr)
        }
    }

    private static func isFileNotFound(_ error: Error) -> Bool {
        let nsError = error as NSError
        return nsError.domain == NSCocoaErrorDomain && nsError.code == NSFileReadNoSuchFileError
    }

    // MARK: - Config

    /// Load a Config from disk, or nil if missing/malformed.
    public func loadConfig() -> Config? {
        queue.sync {
            do {
                let data = try Data(contentsOf: URL(fileURLWithPath: configFile))
                return try JSONDecoder().decode(Config.self, from: data)
            } catch {
                if !Self.isFileNotFound(error) {
                    fputs("PersistedState: failed to load config — \(error.localizedDescription)\n", stderr)
                }
                return nil
            }
        }
    }

    /// Save a Config atomically.
    public func saveConfig(_ config: Config) {
        queue.async(flags: .barrier) {
            do {
                let data = try JSONEncoder().encode(config)
                try data.write(to: URL(fileURLWithPath: self.configFile), options: .atomic)
            } catch {
                fputs("PersistedState: failed to save config — \(error.localizedDescription)\n", stderr)
            }
        }
    }

    // MARK: - Order

    public func loadOrder() -> [String] {
        queue.sync { readOrder() ?? [] }
    }

    private func readOrder() -> [String]? {
        do {
            let data = try Data(contentsOf: URL(fileURLWithPath: orderFile))
            return try JSONDecoder().decode([String].self, from: data)
        } catch {
            if Self.isFileNotFound(error) { return [] }
            fputs("Cannot read workspace order: \(error)\n", stderr)
            return nil
        }
    }

    public func saveOrder(_ order: [String]) {
        queue.sync { writeOrder(order) }
    }

    private func writeOrder(_ order: [String]) {
        do {
            try JSONEncoder().encode(order).write(to: URL(fileURLWithPath: orderFile), options: .atomic)
        } catch {
            fputs("Cannot save workspace order: \(error)\n", stderr)
        }
    }

    public func reconcile(with current: [String]) -> [String] {
        queue.sync {
            guard let saved = readOrder() else { return current }
            let merged = Self.merge(saved: saved, current: current)
            if merged != saved { writeOrder(merged) }
            return merged
        }
    }

    /// Pure merge — testable without file I/O. Keeps saved ordering, deduplicates, appends new.
    public static func merge(saved: [String], current: [String]) -> [String] {
        let currentSet = Set(current)
        var seen = Set<String>()
        var result: [String] = []
        for ws in saved where currentSet.contains(ws) && !seen.contains(ws) {
            result.append(ws)
            seen.insert(ws)
        }
        for ws in current where !seen.contains(ws) {
            result.append(ws)
            seen.insert(ws)
        }
        return result
    }

    // MARK: - File paths exposed for backward compatibility

    /// Absolute paths, matching the former ConfigStore values.
    public var configFilePath: String { configFile }
    public var orderFilePath: String { orderFile }
    public var directoryPath: String { directory }
}

import Foundation

/// Shared on-disk location and helpers for the app's config and state files.
/// Now a thin compatibility shim over `PersistedState` — the deep module that owns the
/// directory, file paths, and failure model. Callers should prefer `PersistedState.shared`.
public enum ConfigStore {
    /// Directory holding all aerospace-invader config and state files.
    public static var directory: String { PersistedState.defaultDirectory }
    /// Absolute path to the hotkey configuration file.
    public static var configFile: String { directory + "/config.json" }
    /// Absolute path to the persisted workspace-order file.
    public static var orderFile: String { directory + "/order.json" }

    /// True when `error` is the Cocoa "file does not exist" error, which is expected on first run.
    static func isFileNotFound(_ error: Error) -> Bool {
        let nsError = error as NSError
        return nsError.domain == NSCocoaErrorDomain && nsError.code == NSFileReadNoSuchFileError
    }
}

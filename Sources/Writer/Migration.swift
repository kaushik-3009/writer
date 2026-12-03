import Foundation

/// Writer's bundle ID was `local.writer.app` until 0.12. macOS keeps settings per bundle ID,
/// so the first launch under the new ID copies the old settings across (the vault, open tabs,
/// theme and the rest) and removes the old figure cache.
enum Migration {
    static let oldBundleID = "local.writer.app"

    /// Copies every setting saved under `old` into `domain` when `domain` has none yet.
    /// Returns how many settings were copied.
    @discardableResult
    static func moveSettings(from old: String = oldBundleID,
                             to defaults: UserDefaults = .standard,
                             domain: String? = Bundle.main.bundleIdentifier) -> Int {
        guard let domain, domain != old,
              defaults.persistentDomain(forName: domain)?.isEmpty ?? true,
              let saved = defaults.persistentDomain(forName: old), !saved.isEmpty else { return 0 }
        for (key, value) in saved { defaults.set(value, forKey: key) }
        if let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first {
            try? FileManager.default.removeItem(at: caches.appendingPathComponent(old, isDirectory: true))
        }
        return saved.count
    }
}

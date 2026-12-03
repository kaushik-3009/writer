import Foundation

/// Settings saved under the old bundle ID move to the new one once, and never overwrite newer ones.
func testMigration() {
    let tag = UUID().uuidString.prefix(8)
    let old = "writer-test-old-\(tag)", new = "writer-test-new-\(tag)"
    let d = UserDefaults(suiteName: new)!
    defer {
        d.removePersistentDomain(forName: new)
        d.removePersistentDomain(forName: old)
    }
    d.setPersistentDomain(["vaultPath": "/tmp/Notes", "openVaults": ["/tmp/Notes"], "fontSize": 17], forName: old)

    let moved = Migration.moveSettings(from: old, to: d, domain: new)
    check("migration: copies every setting", "\(moved)", "3")
    check("migration: vault path", d.string(forKey: "vaultPath") ?? "nil", "/tmp/Notes")
    check("migration: open vaults", "\(d.stringArray(forKey: "openVaults") ?? [])", "[\"/tmp/Notes\"]")
    check("migration: number", "\(d.integer(forKey: "fontSize"))", "17")

    // A second launch, or one with settings of its own, leaves them alone.
    d.set("/tmp/Other", forKey: "vaultPath")
    check("migration: runs once", "\(Migration.moveSettings(from: old, to: d, domain: new))", "0")
    check("migration: keeps newer settings", d.string(forKey: "vaultPath") ?? "nil", "/tmp/Other")
    check("migration: same ID is a no-op", "\(Migration.moveSettings(from: new, to: d, domain: new))", "0")
}

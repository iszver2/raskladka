import Foundation

/// Единые пути программы в `~/Library/Application Support/Raskladka`.
enum RaskladkaPaths {
    static func applicationSupport() -> URL {
        let base = FileManager.default.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        ).first ?? URL(fileURLWithPath: NSHomeDirectory())
            .appendingPathComponent("Library/Application Support", isDirectory: true)
        return base.appendingPathComponent("Raskladka", isDirectory: true)
    }
}

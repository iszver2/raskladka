import Foundation

/// Поиск ресурсов ёфикации и автопереключения: в составе приложения или в каталоге сборки.
public enum YoResources {
    /// Сначала `Bundle.main.resourceURL/Yo/<name>` и `.../Auto/<name>`,
    /// затем `Resources/Yo/<name>` и `Resources/Auto/<name>` от текущего каталога.
    public static func locate(_ name: String) -> URL? {
        let fileManager = FileManager.default
        let folders = ["Yo", "Auto"]
        if let resourceURL = Bundle.main.resourceURL {
            for folder in folders {
                let bundled = resourceURL
                    .appendingPathComponent(folder, isDirectory: true)
                    .appendingPathComponent(name)
                if fileManager.fileExists(atPath: bundled.path) {
                    return bundled
                }
            }
        }
        let base = URL(fileURLWithPath: fileManager.currentDirectoryPath)
            .appendingPathComponent("Resources", isDirectory: true)
        for folder in folders {
            let local = base
                .appendingPathComponent(folder, isDirectory: true)
                .appendingPathComponent(name)
            if fileManager.fileExists(atPath: local.path) {
                return local
            }
        }
        return nil
    }

    /// Слова из файла «не ёфицировать перед точкой»: комментарии после `#`
    /// отбрасываются, пустые строки пропускаются, регистр приводится к нижнему.
    /// Файла нет или он не читается → пустое множество.
    public static func loadSkipBeforeDot(url: URL) -> Set<String> {
        loadWordList(url: url)
    }

    /// Список слов (по одному в строке): комментарии после `#` отбрасываются,
    /// пустые строки пропускаются, регистр приводится к нижнему.
    /// Файла нет или он не читается → пустое множество.
    public static func loadWordList(url: URL) -> Set<String> {
        guard let text = try? String(contentsOf: url, encoding: .utf8) else {
            return []
        }
        var result = Set<String>()
        for rawLine in text.split(whereSeparator: \.isNewline) {
            var line = String(rawLine)
            if let comment = line.firstIndex(of: "#") {
                line = String(line[..<comment])
            }
            line = line.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty else { continue }
            result.insert(line.lowercased())
        }
        return result
    }
}

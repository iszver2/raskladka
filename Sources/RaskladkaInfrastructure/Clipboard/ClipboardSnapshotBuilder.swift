import Foundation

/// Сборка снимка буфера обмена без `NSPasteboard`: каждый элемент приходит как
/// объявленные типы с данными, `nil` — тип не прочитался. Неполный снимок хуже
/// отсутствующего, поэтому любой `nil` или элемент без типов отвергает весь снимок.
public enum ClipboardSnapshotBuilder {
    public static func build(
        items: [[String: Data?]],
        maximumBytes: Int
    ) -> [[String: Data]]? {
        var result: [[String: Data]] = []
        var totalBytes = 0

        for item in items {
            guard !item.isEmpty else {
                return nil
            }
            var entry: [String: Data] = [:]
            for (type, data) in item {
                guard let data else {
                    return nil
                }
                totalBytes += data.count
                guard totalBytes <= maximumBytes else {
                    return nil
                }
                entry[type] = data
            }
            result.append(entry)
        }
        return result
    }
}

import Foundation

/// Состояние файла настроек.
public enum FileStatus: Equatable, Sendable {
    case missing
    case ok
    case corrupted
}

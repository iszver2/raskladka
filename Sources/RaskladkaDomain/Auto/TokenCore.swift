import Foundation

/// Слово-кусок между пробелами: небуквенные края и ядро.
public struct TokenCore: Sendable, Equatable {
    public let leading: String
    public let core: String
    public let trailing: String

    public init(token: String) {
        let characters = Array(token)
        guard let first = characters.firstIndex(where: { $0.isLetter }),
              let last = characters.lastIndex(where: { $0.isLetter })
        else {
            leading = token
            core = ""
            trailing = ""
            return
        }

        leading = String(characters[..<first])
        core = String(characters[first...last])
        trailing = String(characters[(last + 1)...])
    }

    public func rebuilt(withCore newCore: String) -> String {
        leading + newCore + trailing
    }
}

// Диагностика не должна раскрывать текст слова.
extension TokenCore: CustomStringConvertible, CustomDebugStringConvertible {
    public var description: String {
        "TokenCore(leading: \(leading.count), core: \(core.count), trailing: \(trailing.count))"
    }

    public var debugDescription: String {
        description
    }
}

import Foundation
import RaskladkaDomain

/// Неизменяемый снимок на момент нажатия клавиши исправления.
public struct ConversionRequest: Sendable {
    public let buffer: TypingBuffer
    /// Есть, если предыдущая операция заменила слово и буфер с тех пор не менялся.
    public let undo: WordReplacement?
    public let settings: Settings
    public let pair: LayoutPair?
    public let currentLayout: LayoutID?
    public let frontmostBundleID: String?
    public let bufferLoss: BufferLoss?

    public init(
        buffer: TypingBuffer,
        undo: WordReplacement?,
        settings: Settings,
        pair: LayoutPair?,
        currentLayout: LayoutID?,
        frontmostBundleID: String?,
        bufferLoss: BufferLoss? = nil
    ) {
        self.buffer = buffer
        self.undo = undo
        self.settings = settings
        self.pair = pair
        self.currentLayout = currentLayout
        self.frontmostBundleID = frontmostBundleID
        self.bufferLoss = bufferLoss
    }
}

extension ConversionRequest: CustomStringConvertible, CustomDebugStringConvertible {
    public var description: String {
        "ConversionRequest(bufferKeys: \(buffer.keys.count), undo: \(undo != nil),"
            + " pair: \(pair != nil), currentLayout: \(currentLayout?.rawValue ?? "none"),"
            + " frontmost: \(frontmostBundleID != nil))"
    }

    public var debugDescription: String {
        description
    }
}

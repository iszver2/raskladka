import Foundation
import RaskladkaDomain

/// Запрос советчику на оценку только что набранного куска.
public struct AutoQuery: Sendable {
    public let segment: WordSegment
    public let epoch: UInt64
    /// Ревизия буфера на момент запроса: если она изменилась, решение устарело.
    public let bufferRevision: UInt64
    public let pair: LayoutPair
    public let currentLayout: LayoutID?
    public let frontmostBundleID: String?
    public let settings: Settings
    /// Перед куском в буфере есть пробел (`segment.range.lowerBound > 0`).
    public let precededBySpaceInBuffer: Bool

    public init(
        segment: WordSegment,
        epoch: UInt64,
        bufferRevision: UInt64,
        pair: LayoutPair,
        currentLayout: LayoutID?,
        frontmostBundleID: String?,
        settings: Settings,
        precededBySpaceInBuffer: Bool
    ) {
        self.segment = segment
        self.epoch = epoch
        self.bufferRevision = bufferRevision
        self.pair = pair
        self.currentLayout = currentLayout
        self.frontmostBundleID = frontmostBundleID
        self.settings = settings
        self.precededBySpaceInBuffer = precededBySpaceInBuffer
    }

    /// Совместимый конструктор без ревизии буфера.
    public init(
        segment: WordSegment,
        epoch: UInt64,
        pair: LayoutPair,
        currentLayout: LayoutID?,
        frontmostBundleID: String?,
        settings: Settings,
        precededBySpaceInBuffer: Bool
    ) {
        self.init(
            segment: segment,
            epoch: epoch,
            bufferRevision: 0,
            pair: pair,
            currentLayout: currentLayout,
            frontmostBundleID: frontmostBundleID,
            settings: settings,
            precededBySpaceInBuffer: precededBySpaceInBuffer
        )
    }
}

// Диагностика не должна раскрывать набранный текст.
extension AutoQuery: CustomStringConvertible, CustomDebugStringConvertible {
    public var description: String {
        "AutoQuery(keys: \(segment.keys.count), epoch: \(epoch),"
            + " currentLayout: \(currentLayout?.rawValue ?? "none"),"
            + " frontmost: \(frontmostBundleID != nil),"
            + " precededBySpace: \(precededBySpaceInBuffer))"
    }

    public var debugDescription: String {
        description
    }
}

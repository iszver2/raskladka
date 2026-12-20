import Foundation
import RaskladkaDomain

/// Событие журнала: только названия событий и числа, без набранного текста.
public enum LogEvent: Equatable, Sendable {
    case wordReplaced(keys: Int, to: LayoutID, isUndo: Bool)
    case wordAborted
    case wordPartial
    case selectionConverted(characters: Int, to: LayoutID, viaClipboard: Bool, pasted: Bool)
    case selectionUnchanged
    case selectionPartial
    case selectionRefused(RefuseReason)
    case nothingSelected
    case skipped(SkipReason)
    case layoutSwitched(to: LayoutID)
    case layoutSwitchFailed(LayoutID)
    /// Раскладка исправлена по ответу системы; `system` — что сообщает система.
    case layoutCorrected(from: LayoutID, to: LayoutID, system: LayoutID?)
    /// Буква события не совпала с запомненной раскладкой; `system` — что сообщает система.
    case layoutDoubt(stored: LayoutID, symbol: LayoutID, system: LayoutID?)
    case clipboardRestoreSkipped
    case operationTimedOut
    case releaseTimedOut
    case bufferRevisionChanged
    /// Смена программы выбросила задержанные нажатия: они адресованы прежней.
    case heldInputDiscarded(count: Int)
    /// Мышиный перехват создать не удалось: служба работает без сброса по щелчку.
    case mouseTapUnavailable
    /// Поток перехвата не вышел из цикла за отведённое время.
    case tapStopTimedOut
    /// Завершающая отправка остатка не уложилась в срок: остановка продолжилась.
    case finalReleaseTimedOut
    /// Где случилась неудача: программа и роль элемента в фокусе. Без текста.
    case failureContext(app: String?, role: String?)
    /// Какие модификаторы остались зажатыми к концу ожидания.
    case modifiersHeld(names: [String])
    case autoCorrected(kind: AutoKind, keys: Int)
    case autoUndone(kind: AutoKind)
    case autoSkipped(reason: AutoSkipReason)
    case autoPartial
    /// Почему буфер набора был пуст к нажатию исправления.
    case bufferLoss(BufferLoss)
}

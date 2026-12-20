import Foundation

/// Ожидания, общие для сценариев. Собраны в одном месте, чтобы не расходиться по коду.
public enum Timing {
    /// Сколько ждать отпускания Cmd, Ctrl и Option.
    public static let modifiersTimeoutMs = 500
    /// Шаг опроса буфера обмена после Cmd+C.
    public static let clipboardPollStepMs = 10
    /// Предел ожидания изменения буфера обмена после Cmd+C.
    public static let clipboardPollLimitMs = 300
    /// Пауза после Cmd+V: программа-адресат должна успеть вставить текст.
    public static let pastePauseMs = 250
    /// Срок годности ответа советчика автоисправлений.
    public static let autoAdviceTtlMs = 400
}

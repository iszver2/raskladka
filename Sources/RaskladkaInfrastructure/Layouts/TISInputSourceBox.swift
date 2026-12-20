import Carbon

/// Обёртка для переноса `TISInputSource` через `MainThread.run`.
/// Источник — непрозрачный указатель: пересекать границу потоков ему безопасно,
/// если сама работа с ним выполняется только на главном потоке.
struct TISInputSourceBox: @unchecked Sendable {
    let source: TISInputSource?
}

import Foundation
import RaskladkaDomain

/// Чистый автомат координатора: без портов, замков и обращений ко времени.
/// Каждый метод меняет состояние и возвращает список эффектов, которые оболочка
/// выполняет уже вне замка.
struct PipelineCore {
    /// Текущая операция: номер поколения отсекает устаревшие результаты и сторожей.
    struct Operation {
        let generation: UInt64
        let token: OperationToken
        let bufferRevision: UInt64
        let userKeySeq: UInt64
        let layoutBefore: LayoutID?
        /// Был ли перед куском пробел в буфере (для записи отмены текста).
        let precededBySpaceInBuffer: Bool
        /// Ядро исходного слова, если операция запущена как отмена авто-записи.
        var undoneAutoCore: String?
    }

    enum Phase {
        case idle
        case busy(Operation)
        case draining(generation: UInt64)
        /// Аварийная передача остатка: новые переводы запрещены, пока адаптер
        /// не заберёт всё задержанное и не подтвердит передачу.
        case flushing(generation: UInt64)
        /// Служба остановлена: события только пропускаются, операции не запускаются.
        case stopped
    }

    /// Запись для отмены: слово (обратная замена и ревизия буфера) или текст.
    struct UndoAction {
        enum Kind {
            case word(replacement: WordReplacement, revision: UInt64)
            /// `correction` — уже обратная замена.
            case text(correction: TextCorrection, kind: AutoKind, precededBySpaceInBuffer: Bool)
        }

        let kind: Kind
        /// Ядро исходного слова для исключений сеанса; nil — запись создана клавишей исправления.
        let autoOriginalCore: String?
        /// Эпоха ввода в момент создания записи; для `.text` запись живёт только в ней.
        let epoch: UInt64
    }

    private let holdLimitMs: Int
    private let drainLimitMs: Int
    private let policy = BufferPolicy()
    private var lastReset: BufferResetReason?
    private var resetRepeats: Int
    /// Последний записанный в журнал спор. Пока тройка «запомненная, символ, ответ
    /// системы» та же и текущая раскладка не менялась, повторные записи не нужны.
    private var lastLoggedDoubt: LoggedDoubt?

    private struct LoggedDoubt: Equatable {
        let stored: LayoutID
        let symbol: LayoutID
        let system: LayoutID?
    }
    /// Буфер начат сразу после пробела, который напечатала сама программа: слово
    /// в начале буфера имеет известную левую границу.
    private var bufferFollowsOwnSpace = false

    private(set) var settings: Settings
    private var excluded: Set<String>
    private(set) var pair: LayoutPair?
    /// Все включённые раскладки, а не только пара: буферу нужен текст любой из них.
    private(set) var knownLayouts: [LayoutID: KeyboardLayout]
    private(set) var currentLayout: LayoutID? {
        didSet {
            if oldValue != currentLayout {
                lastLoggedDoubt = nil
            }
        }
    }
    private(set) var frontmostBundleID: String?
    private(set) var secureInputActive: Bool
    private(set) var buffer: TypingBuffer
    private(set) var matcher: HotkeyMatcher
    private(set) var undo: UndoAction?
    /// Эпоха ввода: растёт на всём, что делает прежний запрос оценки устаревшим.
    private(set) var inputEpoch: UInt64 = 0
    /// Счётчик пользовательских нажатий: операция, во время которой что-то нажали,
    /// запись для отмены не создаёт.
    private(set) var userKeySeq: UInt64
    private(set) var phase: Phase
    private(set) var generation: UInt64
    private(set) var held: [HeldEvent]
    /// Сколько возвращённых событий отправлено и ещё не прошло обратно через перехват.
    private(set) var pendingReleased: Int
    /// Поколения, чья выданная порция обезврежена сменой адресата. Возвращённые
    /// события этих поколений поглощаются и до новой программы не доходят.
    private(set) var discardedGenerations: Set<UInt64>
    /// Порядок выброса: хранится не больше восьми последних поколений.
    private var discardedOrder: [UInt64]

    private static let maxDiscardedGenerations = 8

    init(
        settings: Settings = Settings(),
        layouts: [KeyboardLayout] = [],
        pair: LayoutPair? = nil,
        holdLimitMs: Int = 1500,
        drainLimitMs: Int = 1000
    ) {
        let validated = SettingsValidator().validate(settings).settings
        self.settings = validated
        self.excluded = Set(validated.excludedBundleIDs)
        self.pair = pair
        self.knownLayouts = Self.dictionary(layouts)
        self.holdLimitMs = holdLimitMs
        self.drainLimitMs = drainLimitMs
        self.currentLayout = nil
        self.frontmostBundleID = nil
        self.secureInputActive = false
        self.buffer = TypingBuffer()
        self.lastReset = nil
        self.resetRepeats = 0
        self.matcher = HotkeyMatcher()
        self.undo = nil
        self.inputEpoch = 0
        self.userKeySeq = 0
        // До явного `resume()` служба остановлена и не запускает операции.
        self.phase = .stopped
        self.generation = 0
        self.held = []
        self.pendingReleased = 0
        self.discardedGenerations = []
        self.discardedOrder = []
    }

    /// Поглощается ли возвращённое событие: смена программы обезвредила
    /// уже выданную порцию этого поколения.
    func isDiscarded(generation: UInt64) -> Bool {
        discardedGenerations.contains(generation)
    }

    var isIdle: Bool {
        if case .idle = phase {
            return true
        }
        return false
    }

    var isStopped: Bool {
        if case .stopped = phase {
            return true
        }
        return false
    }

    // MARK: - События

    /// Начать проверку системы перед спорным нажатием. Если проверка нужна, эпоха
    /// сразу растёт: возврат автооценки, пришедший во время ожидания, устаревает.
    mutating func beginLayoutArbitration(for event: InputEvent, origin: EventOrigin) -> Bool {
        guard origin == .user, !isStopped, !isBlocked else { return false }
        guard case .idle = phase else { return false }
        guard case .key(let press) = event else { return false }
        guard !press.command, !press.control, !press.keyCode.isModifierKey else {
            return false
        }
        // Клавиша исправления текста не набирает: спрашивать систему незачем, а лишний
        // шаг эпохи сорвал бы отмену автоисправления (клавиша может быть буквой с Option).
        guard !settings.hotkey.matches(press) else { return false }
        guard let pair,
              policy.observedLayout(of: press, layouts: knownLayouts, pair: pair) != nil
        else {
            return false
        }
        inputEpoch &+= 1
        return true
    }

    mutating func handle(
        _ event: InputEvent,
        origin: EventOrigin,
        makeHeld: () -> HeldEvent,
        makeToken: () -> OperationToken,
        systemLayout: LayoutID? = nil
    ) -> (Disposition, [PipelineEffect]) {
        // В защищённом поле и после остановки состояние защиты всё равно запоминаем:
        // по нему решается, можно ли копить текст после возобновления.
        if case .secureInputChanged(let active) = event {
            secureInputActive = active
        }
        // Возврат обезвреженного поколения поглощается целиком: буфер,
        // счётчики и запись отмены не трогаем — до программы он не дошёл.
        if case .released(let releasedGeneration) = origin,
           isDiscarded(generation: releasedGeneration) {
            return (.swallow, [])
        }
        if isStopped {
            if case .key = event {
                inputEpoch &+= 1
            }
            return (.pass, [])
        }

        switch event {
        case .mouseDown, .focusChanged, .secureInputChanged, .observationInterrupted:
            return handleContextLoss(event)
        case .key, .keyUp:
            switch origin {
            case .user:
                return handleUserKey(
                    event,
                    makeHeld: makeHeld,
                    makeToken: makeToken,
                    systemLayout: systemLayout
                )
            case .released(let generation):
                return handleReleased(event, generation: generation)
            }
        }
    }

    /// Потеря контекста: операция отменяется. Смена программы выбрасывает задержанные
    /// нажатия — они адресованы прежней; щелчок мыши, защищённый ввод и потеря
    /// наблюдения их сохраняют, потому что адресат мог не измениться.
    private mutating func handleContextLoss(_ event: InputEvent) -> (Disposition, [PipelineEffect]) {
        inputEpoch &+= 1
        let reason: BufferResetReason
        switch event {
        case .mouseDown:
            reason = .mouse
        case .focusChanged:
            reason = .appChanged
        case .secureInputChanged:
            reason = .secureInput
        case .observationInterrupted:
            reason = .observationInterrupted
        default:
            reason = .service
        }
        invalidate(reason: reason)
        _ = matcher.decide(event, hotkey: settings.hotkey)
        var effects: [PipelineEffect] = []
        if case .focusChanged = event {
            effects.append(contentsOf: discardHeld(discardingGeneration: true))
        }
        return (.pass, effects)
    }

    /// Возвращённое нажатие уже было классифицировано, когда пришло от пользователя:
    /// `matcher` для него не вызывается.
    private mutating func handleReleased(
        _ event: InputEvent,
        generation releasedGeneration: UInt64
    ) -> (Disposition, [PipelineEffect]) {
        // Любое вернувшееся нажатие стирает запись для отмены: экран изменился
        // независимо от того, ожидали мы это событие или нет.
        if case .key = event {
            inputEpoch &+= 1
            undo = nil
        }

        let expected: Bool
        if case .draining(let current) = phase,
           current == releasedGeneration,
           pendingReleased > 0 {
            expected = true
        } else {
            expected = false
        }

        guard expected else {
            // Чужое или лишнее событие: на экране появился символ, о котором
            // операция не знает. Отменяем её и сбрасываем доверие к буферу.
            invalidate()
            return (.pass, [])
        }

        pendingReleased -= 1
        if isBlocked {
            resetBuffer(.service)
        } else {
            _ = applyPolicyEvent(event)
        }

        var effects: [PipelineEffect] = []
        if pendingReleased == 0 {
            if held.isEmpty {
                phase = .idle
            } else {
                effects.append(.requestRelease)
            }
        }
        return (.pass, effects)
    }

    private mutating func handleUserKey(
        _ event: InputEvent,
        makeHeld: () -> HeldEvent,
        makeToken: () -> OperationToken,
        systemLayout: LayoutID?
    ) -> (Disposition, [PipelineEffect]) {
        let epochBeforeEvent = inputEpoch
        if case .key = event {
            inputEpoch &+= 1
        }
        // Заблокированный ввод не задерживается и не копится ни в одной фазе.
        if isBlocked {
            matcher.reset()
            resetBuffer(.service)
            undo = nil
            return (.pass, [])
        }

        // Раскладка в нажатии — из кэша перехвата, а он узнаёт о нашем переключении
        // сразу. Уведомление системы может не прийти, поэтому ядро сверяется с каждым
        // нажатием, включая клавишу исправления.
        if case .key(let press) = event, knownLayouts[press.layout] != nil {
            currentLayout = press.layout
        }

        let decision = matcher.decide(event, hotkey: settings.hotkey)
        if case .key = event, decision == .pass {
            userKeySeq &+= 1
            // Любое пользовательское нажатие отменяет возможность вернуть слово,
            // даже если содержимое буфера не изменилось.
            undo = nil
        }

        switch phase {
        case .busy, .draining, .flushing:
            switch decision {
            case .trigger, .swallow:
                return (.swallow, [])
            case .pass:
                held.append(makeHeld())
                return (.hold, [])
            }

        case .idle:
            switch decision {
            case .swallow:
                return (.swallow, [])

            case .pass:
                var effectiveEvent = event
                var effects: [PipelineEffect] = []
                if case .key(let press) = event {
                    let ignoresDoubt = press.command
                        || press.control
                        || press.keyCode.isModifierKey
                    if !ignoresDoubt,
                       let pair,
                       let symbolLayout = policy.observedLayout(
                           of: press,
                           layouts: knownLayouts,
                           pair: pair
                       ) {
                        if systemLayout == symbolLayout {
                            // Память отстала: система уже в раскладке символа.
                            effectiveEvent = .key(press.with(layout: symbolLayout))
                            currentLayout = symbolLayout
                            effects.append(
                                .layoutCorrected(from: press.layout, to: symbolLayout)
                            )
                        } else {
                            let doubt = LoggedDoubt(
                                stored: press.layout,
                                symbol: symbolLayout,
                                system: systemLayout
                            )
                            if doubt != lastLoggedDoubt {
                                lastLoggedDoubt = doubt
                                effects.append(
                                    .log(
                                        .layoutDoubt(
                                            stored: press.layout,
                                            symbol: symbolLayout,
                                            system: systemLayout
                                        )
                                    )
                                )
                            }
                            if systemLayout == press.layout,
                               let text = policy.textByStoredLayout(
                                   of: press,
                                   layouts: knownLayouts,
                                   pair: pair
                               ) {
                                effectiveEvent = .key(press.with(producedText: text))
                            }
                        }
                    }
                }
                let effect = applyPolicyEvent(effectiveEvent)
                if case .key = effectiveEvent,
                   case .append(let key) = effect,
                   key.isSpace,
                   let query = makeAutoQuery() {
                    effects.append(.evaluateAuto(query))
                }
                return (.pass, effects)

            case .trigger:
                var requestSettings = settings
                var validUndo: WordReplacement?
                var autoOriginalCore: String?

                if let action = undo {
                    switch action.kind {
                    case .text(let correction, let kind, let preceded):
                        if action.epoch != epochBeforeEvent {
                            // Запись пережила смену эпохи: отменять нечего.
                            undo = nil
                        } else {
                            undo = nil
                            generation &+= 1
                            inputEpoch &+= 1
                            let token = makeToken()
                            phase = .busy(
                                Operation(
                                    generation: generation,
                                    token: token,
                                    bufferRevision: buffer.revision,
                                    userKeySeq: userKeySeq,
                                    layoutBefore: currentLayout,
                                    precededBySpaceInBuffer: preceded,
                                    undoneAutoCore: action.autoOriginalCore
                                )
                            )
                            let request = AutoApplyRequest(
                                action: .undoText(
                                    correction,
                                    kind: kind,
                                    originalCore: action.autoOriginalCore ?? ""
                                ),
                                expectedBundleID: frontmostBundleID,
                                precededBySpaceInBuffer: preceded,
                                settings: settings
                            )
                            return (
                                .swallow,
                                [
                                    .startAutoOperation(request, token, generation: generation),
                                    .scheduleWatchdog(
                                        generation: generation,
                                        phase: .operation,
                                        afterMs: holdLimitMs
                                    ),
                                ]
                            )
                        }

                    case .word(let replacement, let revision):
                        if revision == buffer.revision {
                            validUndo = replacement
                            autoOriginalCore = action.autoOriginalCore
                            if action.autoOriginalCore != nil {
                                requestSettings.switchLayoutAfterConversion = true
                            }
                        } else {
                            undo = nil
                        }
                    }
                }

                let bufferLoss: BufferLoss?
                if buffer.lastWord() == nil, validUndo == nil {
                    bufferLoss = BufferLoss(
                        reason: lastReset,
                        repeats: resetRepeats,
                        currentLayout: currentLayout
                    )
                } else {
                    bufferLoss = nil
                }
                let request = ConversionRequest(
                    buffer: buffer,
                    undo: validUndo,
                    settings: requestSettings,
                    pair: pair,
                    currentLayout: currentLayout,
                    frontmostBundleID: frontmostBundleID,
                    bufferLoss: bufferLoss
                )
                generation &+= 1
                inputEpoch &+= 1
                let token = makeToken()
                phase = .busy(
                    Operation(
                        generation: generation,
                        token: token,
                        bufferRevision: buffer.revision,
                        userKeySeq: userKeySeq,
                        layoutBefore: currentLayout,
                        precededBySpaceInBuffer: false,
                        undoneAutoCore: autoOriginalCore
                    )
                )
                return (
                    .swallow,
                    [
                        .startOperation(request, token, generation: generation),
                        .scheduleWatchdog(generation: generation, phase: .operation, afterMs: holdLimitMs),
                    ]
                )
            }

        case .stopped:
            return (.pass, [])
        }
    }

    /// Запрос оценки после пробела: только когда автоисправления включены,
    /// программа разрешена, пара есть и последнее слово годится по ключам.
    private func makeAutoQuery() -> AutoQuery? {
        guard settings.anyAutoEnabled else { return nil }
        let disabled = settings.autoDisabledBundleIDs
        if !disabled.isEmpty {
            guard let frontmostBundleID, !disabled.contains(frontmostBundleID) else {
                return nil
            }
        }
        guard let pair else { return nil }
        guard let segment = buffer.lastWord() else { return nil }
        let keys = segment.keys
        guard let last = keys.last, last.isSpace else { return nil }
        guard keys.count >= 2, !keys[keys.count - 2].isSpace else { return nil }
        let wordKeys = keys.dropLast()
        guard (1...40).contains(wordKeys.count) else { return nil }
        guard let first = wordKeys.first else { return nil }
        let layout = first.layout
        guard pair.contains(layout) else { return nil }
        guard keys.allSatisfy({ $0.origin == .verified && $0.layout == layout }) else {
            return nil
        }
        return AutoQuery(
            segment: segment,
            epoch: inputEpoch,
            bufferRevision: buffer.revision,
            pair: pair,
            currentLayout: currentLayout,
            frontmostBundleID: frontmostBundleID,
            settings: settings,
            precededBySpaceInBuffer: segment.range.lowerBound > 0 || bufferFollowsOwnSpace
        )
    }

    mutating func autoEvaluated(
        query: AutoQuery,
        decision: AutoDecision?,
        makeToken: () -> OperationToken
    ) -> [PipelineEffect] {
        guard let decision else { return [] }
        guard case .idle = phase else { return [] }
        guard query.epoch == inputEpoch else { return [] }
        guard !isBlocked else { return [] }
        guard buffer.revision == query.bufferRevision else { return [] }

        generation &+= 1
        inputEpoch &+= 1
        let token = makeToken()
        phase = .busy(
            Operation(
                generation: generation,
                token: token,
                bufferRevision: buffer.revision,
                userKeySeq: userKeySeq,
                layoutBefore: currentLayout,
                precededBySpaceInBuffer: query.precededBySpaceInBuffer,
                undoneAutoCore: nil
            )
        )
        let request = AutoApplyRequest(
            action: .apply(decision),
            expectedBundleID: frontmostBundleID,
            precededBySpaceInBuffer: query.precededBySpaceInBuffer,
            settings: settings
        )
        return [
            .startAutoOperation(request, token, generation: generation),
            .scheduleWatchdog(generation: generation, phase: .operation, afterMs: holdLimitMs),
        ]
    }

    // MARK: - Результат операции и сторож

    mutating func operationFinished(generation: UInt64, outcome: HotkeyOutcome) -> [PipelineEffect] {
        guard case .busy(let operation) = phase, operation.generation == generation else {
            // Устаревший результат и остановленная служба не меняют ничего.
            return []
        }

        var effects: [PipelineEffect] = []
        if operation.token.isCancelled {
            // Результат отменённой операции к буферу не применяется.
            resetBuffer(.service)
            undo = nil
        } else {
            switch outcome {
            case .wordReplaced(let replacement, let isUndo):
                let replaced = buffer.replace(
                    replacement.oldSegment,
                    with: replacement.newKeys,
                    ifRevision: operation.bufferRevision
                )
                if !replaced {
                    resetBuffer(.service)
                    undo = nil
                    effects.append(.log(.bufferRevisionChanged))
                } else {
                    if isUndo, let core = operation.undoneAutoCore {
                        effects.append(.rememberException(core))
                    }
                    if isUndo || userKeySeq != operation.userKeySeq {
                        undo = nil
                    } else {
                        let restoring = operation.layoutBefore
                            ?? TypedWordConversion().sourceLayout(
                                of: WordSegment(range: replacement.range, keys: replacement.oldKeys)
                            )
                            ?? replacement.targetLayout
                        undo = UndoAction(
                            kind: .word(
                                replacement: replacement.undo(restoring: restoring),
                                revision: buffer.revision
                            ),
                            autoOriginalCore: nil,
                            epoch: inputEpoch
                        )
                    }
                }

            case .autoSwitched(let replacement, let originalCore):
                let replaced = buffer.replace(
                    replacement.oldSegment,
                    with: replacement.newKeys,
                    ifRevision: operation.bufferRevision
                )
                if !replaced {
                    resetBuffer(.service)
                    undo = nil
                    effects.append(.log(.bufferRevisionChanged))
                } else if userKeySeq != operation.userKeySeq {
                    undo = nil
                } else {
                    let restoring = replacement.oldKeys.first?.layout ?? replacement.targetLayout
                    undo = UndoAction(
                        kind: .word(
                            replacement: replacement.undo(restoring: restoring),
                            revision: buffer.revision
                        ),
                        autoOriginalCore: originalCore,
                        epoch: inputEpoch
                    )
                }

            case .autoTextCorrected(let correction, let kind, let originalCore):
                resetBuffer(.service)
                bufferFollowsOwnSpace = correction.insertText.hasSuffix(" ")
                if userKeySeq != operation.userKeySeq {
                    undo = nil
                } else {
                    undo = UndoAction(
                        kind: .text(
                            correction: correction.inverse,
                            kind: kind,
                            precededBySpaceInBuffer: operation.precededBySpaceInBuffer
                        ),
                        autoOriginalCore: originalCore,
                        epoch: inputEpoch
                    )
                }

            case .autoTextUndone(_, let originalCore):
                resetBuffer(.service)
                undo = nil
                effects.append(.rememberException(originalCore))

            case .autoSkipped(let reason):
                if reason == .secureInput {
                    secureInputActive = true
                    resetBuffer(.service)
                    undo = nil
                }

            case .autoPartial:
                resetBuffer(.service)
                undo = nil

            case .skipped(.secureInput):
                // Сценарий увидел защищённый ввод раньше уведомления: запоминаем
                // состояние, чтобы следующие буквы не копились.
                secureInputActive = true
                resetBuffer(.service)
                undo = nil

            case .skipped, .nothingSelected, .layoutSwitched:
                break

            case .selectionRefused, .selectionUnchanged:
                // Текст на экране не менялся: если начало слова было неизвестно,
                // оно неизвестно по-прежнему.
                resetBuffer(.service, keepingUnknownPrefix: true)
                undo = nil

            case .wordAborted, .wordPartial, .selectionConverted, .selectionPartial:
                resetBuffer(.service)
                undo = nil
            }
        }

        effects.append(contentsOf: enterDraining(generation))
        if settings.soundsEnabled, let cue = SoundCue.cue(for: outcome, pair: pair) {
            effects.append(.playSound(cue))
        }
        return effects
    }

    mutating func watchdogFired(generation: UInt64, phase: WatchdogPhase) -> [PipelineEffect] {
        switch phase {
        case .operation:
            guard case .busy(let operation) = self.phase, operation.generation == generation else {
                return []
            }
            operation.token.cancel()
            // Зависшая операция могла ничего не изменить на экране: если начало слова
            // было неизвестно, считаем его неизвестным и дальше.
            resetBuffer(.service, keepingUnknownPrefix: true)
            undo = nil
            return [.log(.operationTimedOut)] + enterDraining(generation)

        case .drain:
            guard case .draining(let current) = self.phase, current == generation else {
                return []
            }
            // Доставка не подтверждена: доверие к буферу и записи отмены потеряно.
            resetBuffer(.service)
            undo = nil
            pendingReleased = 0
            // Всегда переходим в flushing, даже если очередь пуста: предыдущая
            // порция могла быть выдана адаптеру, но ещё не отправлена. Очередь
            // возврата подтвердит пустоту через `takeHeldBatch()` уже после того,
            // как она будет отправлена целиком.
            self.phase = .flushing(generation: generation)
            return [
                .log(.releaseTimedOut),
                .requestRelease,
                .scheduleWatchdog(generation: generation, phase: .flush, afterMs: drainLimitMs),
            ]

        case .flush:
            guard case .flushing(let current) = self.phase, current == generation else {
                return []
            }
            // Адаптер так и не забрал остаток: службе нельзя продолжать работу.
            return [.stalled]
        }
    }

    // MARK: - Очередь задержанных

    mutating func takeHeldBatch() -> (generation: UInt64, events: [HeldEvent]) {
        switch phase {
        case .busy:
            return (generation, [])

        case .stopped:
            return (generation, [])

        case .flushing(let batchGeneration):
            guard !held.isEmpty else {
                phase = .idle
                return (batchGeneration, [])
            }
            // В аварийной фазе передаём всё без учёта подтверждений: порядок важнее.
            let batch = held
            held.removeAll()
            return (batchGeneration, batch)

        case .draining(let batchGeneration):
            guard !held.isEmpty else {
                if pendingReleased == 0 {
                    phase = .idle
                }
                return (batchGeneration, [])
            }
            let batch = held
            held.removeAll()
            pendingReleased += batch.count
            return (batchGeneration, batch)

        case .idle:
            // В idle очередь пуста по построению; отдаём на всякий случай без учёта.
            let batch = held
            held.removeAll()
            return (generation, batch)
        }
    }

    mutating func stop() -> [HeldEvent] {
        if case .busy(let operation) = phase {
            operation.token.cancel()
        }
        inputEpoch &+= 1
        phase = .stopped
        pendingReleased = 0
        resetBuffer(.service)
        undo = nil
        matcher.reset()
        let batch = held
        held.removeAll()
        return batch
    }

    /// Только явный запуск после остановки возвращает службу к работе.
    mutating func resume() {
        guard case .stopped = phase else { return }
        inputEpoch &+= 1
        phase = .idle
    }

    // MARK: - Обновления

    /// Смена адресата — атомарный переход: программа, отмена операции и выброс
    /// задержанных нажатий делаются за один вызов.
    mutating func contextChanged(frontmostBundleID id: String?) -> [PipelineEffect] {
        frontmostBundleID = id
        inputEpoch &+= 1
        invalidate(reason: .appChanged)
        _ = matcher.decide(.focusChanged, hotkey: settings.hotkey)
        return discardHeld(discardingGeneration: true)
    }

    mutating func update(settings newSettings: Settings) {
        let validated = SettingsValidator().validate(newSettings).settings
        guard validated != settings else { return }
        settings = validated
        excluded = Set(validated.excludedBundleIDs)
        inputEpoch &+= 1
        invalidate()
        matcher.reset()
    }

    mutating func update(layouts: [KeyboardLayout], pair: LayoutPair?) {
        let dictionary = Self.dictionary(layouts)
        guard dictionary != knownLayouts || pair != self.pair else { return }
        knownLayouts = dictionary
        self.pair = pair
        inputEpoch &+= 1
        invalidate()
        matcher.reset()
    }

    mutating func update(currentLayout: LayoutID?) {
        guard currentLayout != self.currentLayout else { return }
        self.currentLayout = currentLayout
        inputEpoch &+= 1
    }

    mutating func update(secureInput: Bool) {
        guard secureInputActive != secureInput else { return }
        secureInputActive = secureInput
        inputEpoch &+= 1
        invalidate(reason: .secureInput)
        matcher.reset()
    }

    // MARK: - Вспомогательное

    private var isExcluded: Bool {
        guard !excluded.isEmpty else { return false }
        guard let frontmostBundleID else {
            // Неизвестная программа при непустом списке считается исключённой.
            return true
        }
        return excluded.contains(frontmostBundleID)
    }

    private var isBlocked: Bool {
        !settings.enabled || secureInputActive || isExcluded
    }

    private mutating func noteReset(_ reason: BufferResetReason) {
        bufferFollowsOwnSpace = false
        if lastReset == reason {
            resetRepeats += 1
        } else {
            lastReset = reason
            resetRepeats = 1
        }
    }

    private mutating func resetBuffer(
        _ reason: BufferResetReason,
        keepingUnknownPrefix: Bool = false
    ) {
        let wordStartUnknown = buffer.currentWordStartUnknown
        noteReset(reason)
        buffer.reset()
        if keepingUnknownPrefix, wordStartUnknown {
            buffer.markUnknownPrefix()
        }
    }

    @discardableResult
    private mutating func applyPolicyEvent(_ event: InputEvent) -> BufferEffect {
        let effect = policy.effect(of: event, layouts: knownLayouts)
        let resetReason = policy.resetReason(of: event, layouts: knownLayouts)
        let wordStartUnknown = buffer.currentWordStartUnknown
        if let resetReason {
            noteReset(resetReason)
        }
        if effect == .removeLast, buffer.isEmpty {
            // Backspace стёр символ до начала буфера — тот самый пробел.
            bufferFollowsOwnSpace = false
        }
        buffer.apply(effect)
        if case .key = event,
           effect == .reset,
           let resetReason,
           resetReason.losesWordStart {
            // Буква ушла в программу мимо буфера: начало слова неизвестно.
            buffer.markUnknownPrefix()
        } else if case .key = event,
                  effect == .reset,
                  resetReason == .shortcut,
                  wordStartUnknown {
            // Сочетание клавиш новой границы слова не подтверждает (например, ⌘S):
            // потерянная буква осталась на экране перед курсором.
            buffer.markUnknownPrefix()
        }
        if case .append = effect {
            if buffer.isEmpty {
                noteReset(.mergedCharacters)
                buffer.markUnknownPrefix()
            } else {
                lastReset = nil
                resetRepeats = 0
            }
        }
        return effect
    }

    private mutating func invalidate(reason: BufferResetReason = .service) {
        if case .busy(let operation) = phase {
            operation.token.cancel()
        }
        if !isStopped {
            noteReset(reason)
        }
        bufferFollowsOwnSpace = false
        buffer.reset()
        undo = nil
    }

    /// Смена адресата выбрасывает и очередь, и уже выданную порцию. Выданная
    /// порция обезвреживается по поколению: её возврат будет поглощён.
    private mutating func discardHeld(discardingGeneration: Bool) -> [PipelineEffect] {
        var count = held.count
        held.removeAll()

        if discardingGeneration {
            switch phase {
            case .draining(let activeGeneration), .flushing(let activeGeneration):
                discard(generation: activeGeneration)
                count += pendingReleased
                pendingReleased = 0
                phase = .idle
            case .idle, .busy, .stopped:
                break
            }
        }

        guard count > 0 else { return [] }
        return [.log(.heldInputDiscarded(count: count))]
    }

    private mutating func discard(generation: UInt64) {
        if discardedGenerations.insert(generation).inserted {
            discardedOrder.append(generation)
        }
        while discardedOrder.count > Self.maxDiscardedGenerations {
            let oldest = discardedOrder.removeFirst()
            discardedGenerations.remove(oldest)
        }
    }

    private mutating func enterDraining(_ generation: UInt64) -> [PipelineEffect] {
        pendingReleased = 0
        guard !held.isEmpty else {
            phase = .idle
            return []
        }
        phase = .draining(generation: generation)
        return [
            .requestRelease,
            .scheduleWatchdog(generation: generation, phase: .drain, afterMs: drainLimitMs),
        ]
    }

    private static func dictionary(_ layouts: [KeyboardLayout]) -> [LayoutID: KeyboardLayout] {
        var result: [LayoutID: KeyboardLayout] = [:]
        // Повтор идентификатора не должен приводить к падению: побеждает последний.
        for layout in layouts {
            result[layout.id] = layout
        }
        return result
    }
}

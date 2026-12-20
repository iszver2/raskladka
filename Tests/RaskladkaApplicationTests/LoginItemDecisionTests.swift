import Foundation
import RaskladkaApplication
import Testing

@Suite("LoginItemDecision")
struct LoginItemDecisionTests {
    @Test("Нужно ли менять состояние: все сочетания")
    func needsChangeAllCombinations() {
        #expect(!LoginItemDecision.needsChange(requested: true, current: .enabled))
        #expect(LoginItemDecision.needsChange(requested: false, current: .enabled))

        #expect(!LoginItemDecision.needsChange(requested: true, current: .requiresApproval))
        #expect(LoginItemDecision.needsChange(requested: false, current: .requiresApproval))

        #expect(LoginItemDecision.needsChange(requested: true, current: .disabled))
        #expect(!LoginItemDecision.needsChange(requested: false, current: .disabled))

        #expect(!LoginItemDecision.needsChange(requested: true, current: .unavailable))
        #expect(!LoginItemDecision.needsChange(requested: false, current: .unavailable))
    }

    @Test("Подпись под галочкой: все сочетания")
    func noteAllCombinations() {
        #expect(LoginItemDecision.note(requested: true, result: .enabled) == nil)
        #expect(LoginItemDecision.note(requested: false, result: .enabled) == nil)

        let approval = "Разрешите запуск: Системные настройки → Основные → Объекты входа."
        #expect(LoginItemDecision.note(requested: true, result: .requiresApproval) == approval)
        #expect(LoginItemDecision.note(requested: false, result: .requiresApproval) == approval)

        #expect(
            LoginItemDecision.note(requested: true, result: .disabled)
                == "Система не приняла автозапуск."
        )
        #expect(LoginItemDecision.note(requested: false, result: .disabled) == nil)

        let unavailable = "Автозапуск недоступен: программа запущена не из Raskladka.app."
        #expect(LoginItemDecision.note(requested: true, result: .unavailable) == unavailable)
        #expect(LoginItemDecision.note(requested: false, result: .unavailable) == unavailable)
    }
}

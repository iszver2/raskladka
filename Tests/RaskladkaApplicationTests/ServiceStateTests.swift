import Testing
import RaskladkaApplication

@Suite("ServiceState")
struct ServiceStateTests {
    private func inputs(
        enabled: Bool = true,
        hasAccessibilityPermission: Bool = true,
        hasLayoutPair: Bool = true,
        tapHealthy: Bool = true,
        captureCapsLock: Bool = true,
        capsLockConflict: Bool = false
    ) -> ServiceInputs {
        ServiceInputs(
            enabled: enabled,
            hasAccessibilityPermission: hasAccessibilityPermission,
            hasLayoutPair: hasLayoutPair,
            tapHealthy: tapHealthy,
            captureCapsLock: captureCapsLock,
            capsLockConflict: capsLockConflict
        )
    }

    @Test("П-0.9 Пауза: ничего не включено")
    func paused() {
        let plan = ServiceState.resolve(inputs(enabled: false))
        #expect(plan == ServicePlan(
            state: .paused,
            tapEnabled: false,
            capsLockRemapped: false
        ))
    }

    @Test("П-0.9 Нет разрешения: ничего не включено")
    func waitingForPermission() {
        let plan = ServiceState.resolve(inputs(hasAccessibilityPermission: false))
        #expect(plan == ServicePlan(
            state: .waitingForPermission,
            tapEnabled: false,
            capsLockRemapped: false
        ))
    }

    @Test("П-0.9 Нет пары раскладок: ничего не включено")
    func noLayoutPair() {
        let plan = ServiceState.resolve(inputs(hasLayoutPair: false))
        #expect(plan == ServicePlan(
            state: .noLayoutPair,
            tapEnabled: false,
            capsLockRemapped: false
        ))
    }

    @Test("П-0.9 Перехват нездоров: ничего не включено")
    func degraded() {
        let plan = ServiceState.resolve(inputs(tapHealthy: false))
        #expect(plan == ServicePlan(
            state: .degraded,
            tapEnabled: false,
            capsLockRemapped: false
        ))
    }

    @Test("П-0.9 Всё есть: перехват и буфер включены")
    func running() {
        let plan = ServiceState.resolve(inputs())
        #expect(plan == ServicePlan(
            state: .running,
            tapEnabled: true,
            capsLockRemapped: true
        ))
    }

    @Test("П-0.9 Приоритет: пауза важнее отсутствия разрешения и пары")
    func pausedHasTopPriority() {
        let plan = ServiceState.resolve(inputs(
            enabled: false,
            hasAccessibilityPermission: false,
            hasLayoutPair: false,
            tapHealthy: false
        ))
        #expect(plan.state == .paused)
    }

    @Test("П-0.9 Приоритет: разрешение важнее пары, пара важнее здоровья перехвата")
    func lowerStatesRespectOrder() {
        let noPermission = ServiceState.resolve(inputs(
            hasAccessibilityPermission: false,
            hasLayoutPair: false,
            tapHealthy: false
        ))
        #expect(noPermission.state == .waitingForPermission)

        let noPair = ServiceState.resolve(inputs(hasLayoutPair: false, tapHealthy: false))
        #expect(noPair.state == .noLayoutPair)
    }

    @Test("П-0.10 Caps Lock переназначается только в running при captureCapsLock без конфликта")
    func capsLockOnlyWhenRunning() {
        let remapped = ServiceState.resolve(inputs(captureCapsLock: true, capsLockConflict: false))
        #expect(remapped.state == .running)
        #expect(remapped.capsLockRemapped == true)

        let conflict = ServiceState.resolve(inputs(captureCapsLock: true, capsLockConflict: true))
        #expect(conflict.state == .running)
        #expect(conflict.capsLockRemapped == false)

        let disabled = ServiceState.resolve(inputs(captureCapsLock: false, capsLockConflict: false))
        #expect(disabled.capsLockRemapped == false)
    }

    @Test("П-0.10 Во всех прочих состояниях Caps Lock не переназначается")
    func capsLockNeverOutsideRunning() {
        let plans = [
            ServiceState.resolve(inputs(enabled: false, captureCapsLock: true, capsLockConflict: false)),
            ServiceState.resolve(inputs(hasAccessibilityPermission: false, captureCapsLock: true, capsLockConflict: false)),
            ServiceState.resolve(inputs(hasLayoutPair: false, captureCapsLock: true, capsLockConflict: false)),
            ServiceState.resolve(inputs(tapHealthy: false, captureCapsLock: true, capsLockConflict: false)),
        ]
        for plan in plans {
            #expect(plan.state != .running)
            #expect(plan.capsLockRemapped == false)
            #expect(plan.tapEnabled == false)
        }
    }
}

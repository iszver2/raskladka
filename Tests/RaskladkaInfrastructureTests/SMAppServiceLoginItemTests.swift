import Foundation
import RaskladkaInfrastructure
import ServiceManagement
import Testing

@Suite("SMAppServiceLoginItem")
struct SMAppServiceLoginItemTests {
    @Test("Сопоставление известных состояний SMAppService")
    func mapKnownStatuses() {
        #expect(SMAppServiceLoginItem.map(.enabled) == .enabled)
        #expect(SMAppServiceLoginItem.map(.requiresApproval) == .requiresApproval)
        #expect(SMAppServiceLoginItem.map(.notRegistered) == .disabled)
        #expect(SMAppServiceLoginItem.map(.notFound) == .disabled)
    }

    @Test("В тестовом процессе программа запущена не из .app")
    func statusIsUnavailableOutsideAppBundle() {
        #expect(SMAppServiceLoginItem().status() == .unavailable)
    }
}

import Testing
import RaskladkaInfrastructure

@Suite("AppIdentity")
struct AppIdentityTests {
    @Test("идентификатор программы совпадает с новым")
    func bundleID() {
        #expect(AppIdentity.bundleID == "io.github.iszver2.raskladka")
    }
}

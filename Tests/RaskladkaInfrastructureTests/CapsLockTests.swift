import Foundation
import RaskladkaInfrastructure
import Testing

private let capsLockEntry = KeyMappingEntry(
    src: UserKeyMapping.capsLock,
    dst: UserKeyMapping.f18
)
private let escapeEntry = KeyMappingEntry(
    src: UserKeyMapping.capsLock,
    dst: 0x700000029
)
private let otherEntry = KeyMappingEntry(src: 0x700000004, dst: 0x700000005)

@Test("И-4: разбор вывода hidutil property --get UserKeyMapping")
func parseUserKeyMapping() {
    #expect(UserKeyMapping.parse(hidutilOutput: "(null)\n") == [])
    #expect(UserKeyMapping.parse(hidutilOutput: "(\n)\n") == [])
    #expect(UserKeyMapping.parse(hidutilOutput: "(\n\n)\n") == [])

    let one = """
    (
            {
            HIDKeyboardModifierMappingDst = 30064771181;
            HIDKeyboardModifierMappingSrc = 30064771129;
        }
    )
    """
    #expect(UserKeyMapping.parse(hidutilOutput: one) == [capsLockEntry])

    let several = """
    (
            {
            HIDKeyboardModifierMappingDst = 30064771181;
            HIDKeyboardModifierMappingSrc = 30064771129;
        },
            {
            HIDKeyboardModifierMappingSrc = 30064771076;
            HIDKeyboardModifierMappingDst = 30064771077;
        }
    )
    """
    #expect(UserKeyMapping.parse(hidutilOutput: several) == [
        capsLockEntry,
        KeyMappingEntry(src: 30064771076, dst: 30064771077),
    ])

    #expect(UserKeyMapping.parse(hidutilOutput: "не список") == nil)
    #expect(UserKeyMapping.parse(hidutilOutput: "(\n  мусор\n)") == nil)
    #expect(
        UserKeyMapping.parse(hidutilOutput: "(\n  { HIDKeyboardModifierMappingSrc = 1; }\n)") == nil
    )

    let reversed = """
    (
            {
            HIDKeyboardModifierMappingSrc = 30064771129;
            HIDKeyboardModifierMappingDst = 30064771181;
        }
    )
    """
    #expect(UserKeyMapping.parse(hidutilOutput: reversed) == [capsLockEntry])
}

@Test("И-4: строгий разбор hidutil — таблица отклонений")
func strictParseRejectsDeviations() {
    func output(_ block: String) -> String {
        "(\n    { \(block) }\n)"
    }

    #expect(UserKeyMapping.parse(hidutilOutput: output(
        "HIDKeyboardModifierMappingSrc = 30064771129;"
            + " HIDKeyboardModifierMappingDst = 30064771181;"
    )) == [capsLockEntry])

    // Поле без числа: раньше значение могло быть взято из соседнего поля.
    #expect(UserKeyMapping.parse(hidutilOutput: output(
        "HIDKeyboardModifierMappingSrc = invalid;"
            + " HIDKeyboardModifierMappingDst = 30064771181;"
    )) == nil)

    // Шестнадцатеричное значение запрещено.
    #expect(UserKeyMapping.parse(hidutilOutput: output(
        "HIDKeyboardModifierMappingSrc = 0x10;"
            + " HIDKeyboardModifierMappingDst = 30064771181;"
    )) == nil)

    // Лишнее поле.
    #expect(UserKeyMapping.parse(hidutilOutput: output(
        "HIDKeyboardModifierMappingSrc = 1;"
            + " HIDKeyboardModifierMappingDst = 2;"
            + " HIDKeyboardModifierMappingOther = 3;"
    )) == nil)

    // Пустой блок и недостающее поле.
    #expect(UserKeyMapping.parse(hidutilOutput: output("")) == nil)
    #expect(UserKeyMapping.parse(hidutilOutput: output(
        "HIDKeyboardModifierMappingSrc = 1;"
    )) == nil)
    #expect(UserKeyMapping.parse(hidutilOutput: output(
        "HIDKeyboardModifierMappingSrc = 1;"
            + " HIDKeyboardModifierMappingSrc = 2;"
    )) == nil)
}

@Test("И-7: hidutil с зависшей командой завершается по тайм-ауту")
func hidutilTimesOut() throws {
    let directory = try TestFiles.makeTemporaryDirectory()
    defer { TestFiles.remove(directory) }

    let script = directory.appendingPathComponent("slow-hidutil")
    try "#!/bin/sh\nexec /bin/sleep 10\n".write(to: script, atomically: true, encoding: .utf8)
    try FileManager.default.setAttributes(
        [.posixPermissions: 0o755],
        ofItemAtPath: script.path
    )

    let runner = ProcessHidutilRunner(executableURL: script)
    let started = Date()
    #expect(runner.get() == nil)
    #expect(Date().timeIntervalSince(started) < 3)
}

@Test("И-4: аргумент --set в десятичных числах")
func setArgumentUsesDecimals() {
    let argument = UserKeyMapping.setArgument(for: [capsLockEntry])
    #expect(
        argument
            == "{\"UserKeyMapping\":[{\"HIDKeyboardModifierMappingSrc\":30064771129,"
            + "\"HIDKeyboardModifierMappingDst\":30064771181}]}"
    )
}

@Test("И-5: решение об установке переназначения")
func decideInstallMapping() {
    #expect(
        UserKeyMapping.decideInstall(current: [], ownership: .absent)
            == .install(newList: [capsLockEntry])
    )
    #expect(
        UserKeyMapping.decideInstall(current: [otherEntry], ownership: .absent)
            == .install(newList: [otherEntry, capsLockEntry])
    )
    #expect(
        UserKeyMapping.decideInstall(current: [escapeEntry], ownership: .absent)
            == .conflict(existingDst: escapeEntry.dst)
    )
    #expect(
        UserKeyMapping.decideInstall(current: [capsLockEntry], ownership: .absent) == .useExisting
    )
    #expect(
        UserKeyMapping.decideInstall(current: [capsLockEntry], ownership: .installed) == .useExisting
    )
}

@Test("И-5а: снятие переназначения")
func decideUninstallMapping() {
    #expect(
        UserKeyMapping.decideUninstall(current: [otherEntry, capsLockEntry], ownership: .installed)
            == [otherEntry]
    )
    #expect(UserKeyMapping.decideUninstall(current: [capsLockEntry], ownership: .absent) == nil)
    #expect(UserKeyMapping.decideUninstall(current: [otherEntry], ownership: .installed) == nil)
    #expect(UserKeyMapping.decideUninstall(current: [escapeEntry], ownership: .installed) == nil)
}

@Test("И-5б: файл владения переназначением")
func ownershipFile() throws {
    let directory = try TestFiles.makeTemporaryDirectory()
    defer { TestFiles.remove(directory) }

    let url = directory.appendingPathComponent("capslock-remap.json")
    let file = RemapOwnershipFile(url: url)
    #expect(file.load() == nil)

    let ownership = RemapOwnership(
        installedAt: Date(timeIntervalSince1970: 1_700_000_000),
        pid: 1234,
        entry: capsLockEntry
    )
    try file.save(ownership)

    let loaded = try #require(file.load())
    #expect(loaded.pid == ownership.pid)
    #expect(loaded.entry == ownership.entry)

    try Data("не json".utf8).write(to: url)
    #expect(file.load() == nil)

    file.remove()
    #expect(!file.exists)
    #expect(file.load() == nil)
}

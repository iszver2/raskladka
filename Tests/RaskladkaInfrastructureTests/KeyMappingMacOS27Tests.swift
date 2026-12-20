import Foundation
import RaskladkaApplication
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

private let nullValue = "(null)"
private let emptyValue = "(\n)"
private let capsLockValue = """
(
        {
        HIDKeyboardModifierMappingDst = 30064771181;
        HIDKeyboardModifierMappingSrc = 30064771129;
    }
)
"""
private let otherValue = """
(
        {
        HIDKeyboardModifierMappingDst = 30064771077;
        HIDKeyboardModifierMappingSrc = 30064771076;
    }
)
"""
private let escapeValue = """
(
        {
        HIDKeyboardModifierMappingDst = 30064771113;
        HIDKeyboardModifierMappingSrc = 30064771129;
    }
)
"""
private let foreignThenOursValue = """
(
        {
        HIDKeyboardModifierMappingDst = 30064771077;
        HIDKeyboardModifierMappingSrc = 30064771076;
    },
        {
        HIDKeyboardModifierMappingDst = 30064771181;
        HIDKeyboardModifierMappingSrc = 30064771129;
    }
)
"""
private let malformedValue = """
(
        {
        HIDKeyboardModifierMappingSrc = 30064771129;
    }
)
"""

private let registryIDs = ["100000ab6", "100000bee", "1000009cd", "100000a72"]

private func table(_ values: [String]) -> String {
    let header = "RegistryID  Key                   Value"
    let rows = values.enumerated().map { index, value in
        "\(registryIDs[index % registryIDs.count])   UserKeyMapping   \(value)"
    }
    return ([header] + rows).joined(separator: "\n")
}

private let tableAllNullSample = table([nullValue, nullValue, nullValue])
private let tableAfterResetSample = table([emptyValue, emptyValue, nullValue])
private let tableInstalledSample = table([
    capsLockValue,
    capsLockValue,
    capsLockValue,
    nullValue,
])
private let tablePartialSample = table([capsLockValue, emptyValue, nullValue])
private let tableFullAfterPartialSample = table([
    capsLockValue,
    capsLockValue,
    capsLockValue,
    nullValue,
])
private let tableWithoutCapsLockSample = table([emptyValue, emptyValue, nullValue])
private let tableForeignPartialSample = table([foreignThenOursValue, otherValue, nullValue])
private let tableForeignAllSample = table([foreignThenOursValue, foreignThenOursValue])
private let tableDifferentForeignSample = table([capsLockValue, otherValue])
private let tableMalformedSample = table([capsLockValue, malformedValue])
private let tableHeaderOnlySample = "RegistryID  Key                   Value"
private let tableStrayLineSample = """
RegistryID  Key                   Value
лишняя строка
100000ab6   UserKeyMapping   (null)
"""
private let tableEscapeSample = table([escapeValue, escapeValue])

private let oldNullSample = "(null)\n"
private let oldEmptySample = "(\n)\n"
private let oldOneEntrySample = """
(
        {
        HIDKeyboardModifierMappingDst = 30064771181;
        HIDKeyboardModifierMappingSrc = 30064771129;
    }
)
"""

private let allSamples = [
    tableAllNullSample,
    tableAfterResetSample,
    tableInstalledSample,
    tablePartialSample,
    tableForeignPartialSample,
    tableForeignAllSample,
    tableDifferentForeignSample,
    tableMalformedSample,
    tableHeaderOnlySample,
    tableStrayLineSample,
    tableEscapeSample,
    oldNullSample,
    oldEmptySample,
    oldOneEntrySample,
    "не список",
]

@Test("macOS 27: таблица — все службы (null)")
func tableAllNull() {
    #expect(
        UserKeyMapping.read(hidutilOutput: tableAllNullSample)
            == KeyMappingReading(entries: [], capsLockRemapPartial: false)
    )
}

@Test("macOS 27: таблица после сброса — пустые списки и (null)")
func tableAfterReset() {
    #expect(
        UserKeyMapping.read(hidutilOutput: tableAfterResetSample)
            == KeyMappingReading(entries: [], capsLockRemapPartial: false)
    )
}

@Test("macOS 27: таблица после установки — запись у всех участвующих служб")
func tableAfterInstall() {
    #expect(
        UserKeyMapping.read(hidutilOutput: tableInstalledSample)
            == KeyMappingReading(entries: [capsLockEntry], capsLockRemapPartial: false)
    )
}

@Test("macOS 27: таблица — частичная запись Caps Lock → F18")
func tablePartialRemap() {
    #expect(
        UserKeyMapping.read(hidutilOutput: tablePartialSample)
            == KeyMappingReading(entries: [capsLockEntry], capsLockRemapPartial: true)
    )
}

@Test("macOS 27: таблица — чужая запись у всех, наша у части")
func tableForeignPartial() {
    #expect(
        UserKeyMapping.read(hidutilOutput: tableForeignPartialSample)
            == KeyMappingReading(
                entries: [otherEntry, capsLockEntry],
                capsLockRemapPartial: true
            )
    )
}

@Test("macOS 27: таблица — чужая и наша запись у всех служб")
func tableForeignAll() {
    #expect(
        UserKeyMapping.read(hidutilOutput: tableForeignAllSample)
            == KeyMappingReading(
                entries: [otherEntry, capsLockEntry],
                capsLockRemapPartial: false
            )
    )
}

@Test("macOS 27: таблица — разные чужие списки служб не сводятся")
func tableDifferentForeignLists() {
    #expect(UserKeyMapping.read(hidutilOutput: tableDifferentForeignSample) == nil)
}

@Test("macOS 27: таблица — отклонения формата")
func tableRejectsDeviations() {
    #expect(UserKeyMapping.read(hidutilOutput: tableMalformedSample) == nil)
    #expect(UserKeyMapping.read(hidutilOutput: tableHeaderOnlySample) == nil)
    #expect(UserKeyMapping.read(hidutilOutput: tableStrayLineSample) == nil)
}

@Test("macOS 27: старый формат и совпадение parse с read")
func oldFormatAndParseAgreement() {
    #expect(
        UserKeyMapping.read(hidutilOutput: oldNullSample)
            == KeyMappingReading(entries: [], capsLockRemapPartial: false)
    )
    #expect(
        UserKeyMapping.read(hidutilOutput: oldEmptySample)
            == KeyMappingReading(entries: [], capsLockRemapPartial: false)
    )
    #expect(
        UserKeyMapping.read(hidutilOutput: oldOneEntrySample)
            == KeyMappingReading(entries: [capsLockEntry], capsLockRemapPartial: false)
    )

    for sample in allSamples {
        #expect(
            UserKeyMapping.parse(hidutilOutput: sample)
                == UserKeyMapping.read(hidutilOutput: sample)?.entries
        )
    }
}

@Test("macOS 27: таблица — Caps Lock → Escape у всех служб")
func tableForeignEscape() {
    #expect(
        UserKeyMapping.read(hidutilOutput: tableEscapeSample)
            == KeyMappingReading(entries: [escapeEntry], capsLockRemapPartial: false)
    )
}

/// Подставной `hidutil` с табличным выводом macOS 27: отдаёт заранее
/// заданные ответы по очереди (последний повторяется) и помнит аргументы `set`.
private final class TableFakeHidutil: HidutilRunning, @unchecked Sendable {
    private let lock = NSLock()
    private var outputs: [String]
    private var arguments: [String] = []

    init(_ outputs: [String]) {
        self.outputs = outputs
    }

    var setArguments: [String] {
        lock.lock()
        defer { lock.unlock() }
        return arguments
    }

    func get() -> String? {
        lock.lock()
        defer { lock.unlock() }
        guard !outputs.isEmpty else {
            return nil
        }
        if outputs.count == 1 {
            return outputs[0]
        }
        return outputs.removeFirst()
    }

    func set(_ argument: String) -> Bool {
        lock.lock()
        arguments.append(argument)
        lock.unlock()
        return true
    }
}

private func makeRemapper(
    directory: URL,
    hidutil: TableFakeHidutil
) -> HidutilCapsLockRemapper {
    HidutilCapsLockRemapper(ownershipDirectory: directory, hidutil: hidutil)
}

private func ownershipFile(in directory: URL) -> RemapOwnershipFile {
    RemapOwnershipFile(url: directory.appendingPathComponent("capslock-remap.json"))
}

private func writeOwnership(phase: RemapPhase, in directory: URL) throws {
    try ownershipFile(in: directory).save(
        RemapOwnership(
            installedAt: Date(timeIntervalSince1970: 1_700_000_000),
            pid: 42,
            entry: capsLockEntry,
            phase: phase
        )
    )
}

@Test("macOS 27: табличный вывод «все (null)» — установка ставит запись")
func tableInstallFromAllNull() throws {
    let directory = try TestFiles.makeTemporaryDirectory()
    defer { TestFiles.remove(directory) }

    let hidutil = TableFakeHidutil([tableAllNullSample, tableInstalledSample])
    let remapper = makeRemapper(directory: directory, hidutil: hidutil)

    #expect(remapper.install() == .installedByUs)
    #expect(hidutil.setArguments == [UserKeyMapping.setArgument(for: [capsLockEntry])])
    #expect(ownershipFile(in: directory).load()?.phase == .installed)
}

@Test("macOS 27: владение наше, частичная таблица — доустановка")
func tableInstallCompletesPartialRemap() throws {
    let directory = try TestFiles.makeTemporaryDirectory()
    defer { TestFiles.remove(directory) }

    try writeOwnership(phase: .installed, in: directory)
    let hidutil = TableFakeHidutil([tablePartialSample, tableFullAfterPartialSample])
    let remapper = makeRemapper(directory: directory, hidutil: hidutil)

    #expect(remapper.install() == .installedByUs)
    #expect(hidutil.setArguments == [UserKeyMapping.setArgument(for: [capsLockEntry])])
    #expect(ownershipFile(in: directory).load()?.phase == .installed)
}

@Test("macOS 27: владения нет, частичная таблица — ничего не меняем")
func tablePartialWithoutOwnershipIsKept() throws {
    let directory = try TestFiles.makeTemporaryDirectory()
    defer { TestFiles.remove(directory) }

    let hidutil = TableFakeHidutil([tablePartialSample])
    let remapper = makeRemapper(directory: directory, hidutil: hidutil)

    #expect(remapper.install() == .installedByOther)
    #expect(hidutil.setArguments.isEmpty)
    #expect(!ownershipFile(in: directory).exists)
}

@Test("macOS 27: снятие частичной записи на macOS 27")
func tableUninstallPartialRemap() throws {
    let directory = try TestFiles.makeTemporaryDirectory()
    defer { TestFiles.remove(directory) }

    try writeOwnership(phase: .installed, in: directory)
    let hidutil = TableFakeHidutil([tablePartialSample, tableWithoutCapsLockSample])
    let remapper = makeRemapper(directory: directory, hidutil: hidutil)

    #expect(remapper.uninstall())
    #expect(hidutil.setArguments == [UserKeyMapping.setArgument(for: [])])
    #expect(!ownershipFile(in: directory).exists)
}

@Test("macOS 27: разные чужие списки в таблице — состояние неизвестно")
func tableDifferentForeignListsAreUnknown() throws {
    let directory = try TestFiles.makeTemporaryDirectory()
    defer { TestFiles.remove(directory) }

    let hidutil = TableFakeHidutil([tableDifferentForeignSample])
    let remapper = makeRemapper(directory: directory, hidutil: hidutil)

    #expect(remapper.status() == .unknown)
    #expect(remapper.install() == .unknown)
    #expect(hidutil.setArguments.isEmpty)
}

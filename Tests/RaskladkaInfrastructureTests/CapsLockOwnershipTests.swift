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

/// Подставной `hidutil`: хранит список записей и умеет отказать в `set`,
/// «принять» `set` без изменения списка и не ответить на чтение.
/// `@unchecked Sendable`: изменяемое состояние под `NSLock`.
private final class FakeHidutil: HidutilRunning, @unchecked Sendable {
    private let lock = NSLock()
    private var storedEntries: [KeyMappingEntry] = []
    private var getFails = false
    private var setResults: [Bool] = []
    private var appliesSet = true
    private var arguments: [String] = []

    var entries: [KeyMappingEntry] {
        get {
            lock.lock()
            defer { lock.unlock() }
            return storedEntries
        }
        set {
            lock.lock()
            storedEntries = newValue
            lock.unlock()
        }
    }

    var failsGet: Bool {
        get {
            lock.lock()
            defer { lock.unlock() }
            return getFails
        }
        set {
            lock.lock()
            getFails = newValue
            lock.unlock()
        }
    }

    /// Очередь ответов `set`; пустая — успех.
    func queueSetResults(_ results: [Bool]) {
        lock.lock()
        setResults = results
        lock.unlock()
    }

    /// `false` — `set` возвращает успех, но список не меняется.
    func setAppliesChanges(_ applies: Bool) {
        lock.lock()
        appliesSet = applies
        lock.unlock()
    }

    var setArguments: [String] {
        lock.lock()
        defer { lock.unlock() }
        return arguments
    }

    func get() -> String? {
        lock.lock()
        if getFails {
            lock.unlock()
            return nil
        }
        let entries = storedEntries
        lock.unlock()
        return Self.render(entries)
    }

    func set(_ argument: String) -> Bool {
        lock.lock()
        arguments.append(argument)
        let result = setResults.isEmpty ? true : setResults.removeFirst()
        let applies = appliesSet
        lock.unlock()

        if result && applies, let parsed = Self.parse(argument) {
            entries = parsed
        }
        return result
    }

    private static func render(_ entries: [KeyMappingEntry]) -> String {
        guard !entries.isEmpty else {
            return "(null)\n"
        }
        let blocks = entries.map { entry in
            """
            {
                    HIDKeyboardModifierMappingSrc = \(entry.src);
                    HIDKeyboardModifierMappingDst = \(entry.dst);
                }
            """
        }
        return "(\n    " + blocks.joined(separator: ",\n    ") + "\n)\n"
    }

    private static func parse(_ argument: String) -> [KeyMappingEntry]? {
        guard let data = argument.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data),
              let dictionary = object as? [String: Any],
              let list = dictionary["UserKeyMapping"] as? [[String: Any]]
        else {
            return nil
        }
        var entries: [KeyMappingEntry] = []
        for item in list {
            guard let src = (item["HIDKeyboardModifierMappingSrc"] as? NSNumber)?.uint64Value,
                  let dst = (item["HIDKeyboardModifierMappingDst"] as? NSNumber)?.uint64Value
            else {
                return nil
            }
            entries.append(KeyMappingEntry(src: src, dst: dst))
        }
        return entries
    }
}

private func makeRemapper(
    directory: URL,
    hidutil: FakeHidutil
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

@Test("И-6: решение об установке для всех сочетаний файла владения и записей")
func installDecisionTable() {
    let states: [RemapOwnershipState] = [.absent, .installing, .installed]
    let cases: [(records: [KeyMappingEntry], expected: InstallDecision)] = [
        ([], .install(newList: [capsLockEntry])),
        ([capsLockEntry], .useExisting),
        ([escapeEntry], .conflict(existingDst: escapeEntry.dst)),
        ([otherEntry], .install(newList: [otherEntry, capsLockEntry])),
        ([otherEntry, escapeEntry], .conflict(existingDst: escapeEntry.dst)),
    ]

    for state in states {
        for item in cases {
            #expect(
                UserKeyMapping.decideInstall(current: item.records, ownership: state)
                    == item.expected
            )
        }
    }
}

@Test("И-6: решение о снятии для всех сочетаний файла владения и записей")
func uninstallDecisionTable() {
    let recordSets: [[KeyMappingEntry]] = [
        [],
        [capsLockEntry],
        [escapeEntry],
        [otherEntry],
        [otherEntry, capsLockEntry],
        [otherEntry, escapeEntry],
    ]
    let expected: [[KeyMappingEntry]?] = [
        nil,
        [],
        nil,
        nil,
        [otherEntry],
        nil,
    ]

    for records in recordSets {
        #expect(UserKeyMapping.decideUninstall(current: records, ownership: .absent) == nil)
    }

    for state in [RemapOwnershipState.installing, .installed] {
        for (index, records) in recordSets.enumerated() {
            #expect(
                UserKeyMapping.decideUninstall(current: records, ownership: state)
                    == expected[index]
            )
        }
    }
}

@Test("И-7: установка пишет installing, затем installed и становится нашей")
func installWritesOwnershipPhases() throws {
    let directory = try TestFiles.makeTemporaryDirectory()
    defer { TestFiles.remove(directory) }

    let hidutil = FakeHidutil()
    let remapper = makeRemapper(directory: directory, hidutil: hidutil)

    #expect(remapper.install() == .installedByUs)
    #expect(hidutil.entries == [capsLockEntry])
    #expect(remapper.status() == .installedByUs)
    #expect(ownershipFile(in: directory).load()?.phase == .installed)
    #expect(hidutil.setArguments.count == 1)
}

@Test("И-7: отказ set при установке удаляет файл владения")
func installRefusedRemovesOwnership() throws {
    let directory = try TestFiles.makeTemporaryDirectory()
    defer { TestFiles.remove(directory) }

    let hidutil = FakeHidutil()
    hidutil.queueSetResults([false])
    let remapper = makeRemapper(directory: directory, hidutil: hidutil)

    #expect(remapper.install() == .notInstalled)
    #expect(!ownershipFile(in: directory).exists)
    #expect(remapper.status() == .notInstalled)
}

@Test("И-7: set вернул успех, но запись не появилась — файл удалён")
func installWithoutRecordRemovesOwnership() throws {
    let directory = try TestFiles.makeTemporaryDirectory()
    defer { TestFiles.remove(directory) }

    let hidutil = FakeHidutil()
    hidutil.setAppliesChanges(false)
    let remapper = makeRemapper(directory: directory, hidutil: hidutil)

    #expect(remapper.install() == .notInstalled)
    #expect(!ownershipFile(in: directory).exists)
}

@Test("И-7: status при installing и отсутствии записи не трогает файл")
func crashAfterInstallingBeforeSet() throws {
    let directory = try TestFiles.makeTemporaryDirectory()
    defer { TestFiles.remove(directory) }

    try writeOwnership(phase: .installing, in: directory)
    let hidutil = FakeHidutil()
    let remapper = makeRemapper(directory: directory, hidutil: hidutil)

    #expect(remapper.status() == .notInstalled)
    #expect(ownershipFile(in: directory).exists)
}

@Test("И-7: падение после set и до installed — status и uninstall восстанавливают владение")
func crashAfterSetBeforeInstalled() throws {
    let directory = try TestFiles.makeTemporaryDirectory()
    defer { TestFiles.remove(directory) }

    try writeOwnership(phase: .installing, in: directory)
    let hidutil = FakeHidutil()
    hidutil.entries = [capsLockEntry]
    let remapper = makeRemapper(directory: directory, hidutil: hidutil)

    #expect(remapper.status() == .installedByUs)
    #expect(remapper.uninstall())
    #expect(hidutil.entries.isEmpty)
    #expect(!ownershipFile(in: directory).exists)
}

@Test("И-7: отказ set при снятии оставляет файл, повторное снятие работает")
func uninstallRefusedKeepsOwnership() throws {
    let directory = try TestFiles.makeTemporaryDirectory()
    defer { TestFiles.remove(directory) }

    try writeOwnership(phase: .installed, in: directory)
    let hidutil = FakeHidutil()
    hidutil.entries = [capsLockEntry]
    hidutil.queueSetResults([false])
    let remapper = makeRemapper(directory: directory, hidutil: hidutil)

    #expect(!remapper.uninstall())
    #expect(ownershipFile(in: directory).exists)
    #expect(hidutil.entries == [capsLockEntry])

    #expect(remapper.uninstall())
    #expect(hidutil.entries.isEmpty)
    #expect(!ownershipFile(in: directory).exists)
}

@Test("И-7: чужая подходящая запись не снимается и не переустанавливается")
func foreignRemapIsKept() throws {
    let directory = try TestFiles.makeTemporaryDirectory()
    defer { TestFiles.remove(directory) }

    let hidutil = FakeHidutil()
    hidutil.entries = [capsLockEntry]
    let remapper = makeRemapper(directory: directory, hidutil: hidutil)

    #expect(remapper.status() == .installedByOther)
    #expect(remapper.install() == .installedByOther)
    #expect(hidutil.setArguments.isEmpty)
    #expect(remapper.uninstall())
    #expect(hidutil.entries == [capsLockEntry])
    #expect(!ownershipFile(in: directory).exists)
}

@Test("И-7: конфликт Caps Lock не меняет список")
func conflictLeavesMapping() throws {
    let directory = try TestFiles.makeTemporaryDirectory()
    defer { TestFiles.remove(directory) }

    let hidutil = FakeHidutil()
    hidutil.entries = [escapeEntry]
    let remapper = makeRemapper(directory: directory, hidutil: hidutil)

    #expect(remapper.status() == .conflict(existingDst: escapeEntry.dst))
    #expect(remapper.install() == .conflict(existingDst: escapeEntry.dst))
    #expect(hidutil.setArguments.isEmpty)
    #expect(hidutil.entries == [escapeEntry])
}

@Test("И-7: status без записи не трогает устаревший файл владения")
func staleOwnershipIsKeptByStatus() throws {
    let directory = try TestFiles.makeTemporaryDirectory()
    defer { TestFiles.remove(directory) }

    try writeOwnership(phase: .installed, in: directory)
    let hidutil = FakeHidutil()
    let remapper = makeRemapper(directory: directory, hidutil: hidutil)

    #expect(remapper.status() == .notInstalled)
    #expect(ownershipFile(in: directory).exists)
}

@Test("И-7: испорченный файл и чужая запись — installedByOther, uninstall не снимает")
func corruptedOwnershipDoesNotClaimForeignRemap() throws {
    let directory = try TestFiles.makeTemporaryDirectory()
    defer { TestFiles.remove(directory) }

    let url = directory.appendingPathComponent("capslock-remap.json")
    try Data("не json".utf8).write(to: url)

    let hidutil = FakeHidutil()
    hidutil.entries = [capsLockEntry]
    let remapper = makeRemapper(directory: directory, hidutil: hidutil)

    #expect(remapper.status() == .installedByOther)
    #expect(remapper.uninstall())
    #expect(hidutil.entries == [capsLockEntry])
    #expect(hidutil.setArguments.isEmpty)
    #expect(!ownershipFile(in: directory).exists)
}

@Test("И-7: install заменяет испорченный файл владения корректным")
func installReplacesCorruptedOwnership() throws {
    let directory = try TestFiles.makeTemporaryDirectory()
    defer { TestFiles.remove(directory) }

    let url = directory.appendingPathComponent("capslock-remap.json")
    try Data("не json".utf8).write(to: url)

    let hidutil = FakeHidutil()
    let remapper = makeRemapper(directory: directory, hidutil: hidutil)

    #expect(remapper.install() == .installedByUs)
    #expect(hidutil.entries == [capsLockEntry])
    #expect(ownershipFile(in: directory).load()?.phase == .installed)
}

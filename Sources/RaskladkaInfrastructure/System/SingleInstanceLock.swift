import Darwin
import Foundation

/// Один экземпляр программы: исключительная блокировка файла через `flock`.
/// `@unchecked Sendable`: изменяемый дескриптор защищён `NSLock`.
public final class SingleInstanceLock: @unchecked Sendable {
    public let url: URL

    private let lock = NSLock()
    private var descriptor: Int32 = -1

    public init(url: URL = SingleInstanceLock.defaultURL()) {
        self.url = url
    }

    public static func defaultURL() -> URL {
        RaskladkaPaths.applicationSupport().appendingPathComponent("raskladka.lock")
    }

    public func acquire() -> Bool {
        lock.lock()
        defer { lock.unlock() }

        if descriptor >= 0 {
            return true
        }
        try? FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )

        let descriptor = url.path.withCString { path in
            open(path, O_CREAT | O_RDWR, 0o644)
        }
        guard descriptor >= 0 else {
            return false
        }
        guard flock(descriptor, LOCK_EX | LOCK_NB) == 0 else {
            _ = close(descriptor)
            return false
        }
        self.descriptor = descriptor
        return true
    }

    public func release() {
        lock.lock()
        defer { lock.unlock() }

        guard descriptor >= 0 else {
            return
        }
        _ = flock(descriptor, LOCK_UN)
        _ = close(descriptor)
        descriptor = -1
    }
}

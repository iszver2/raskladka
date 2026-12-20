import Darwin
import Foundation

/// Настоящий `hidutil` из системного каталога.
public struct ProcessHidutilRunner: HidutilRunning {
    public let executableURL: URL

    public init(executableURL: URL = URL(fileURLWithPath: "/usr/bin/hidutil")) {
        self.executableURL = executableURL
    }

    public func get() -> String? {
        guard let result = run(["property", "--get", "UserKeyMapping"]),
              result.exitCode == 0
        else {
            return nil
        }
        return result.stdout
    }

    public func set(_ argument: String) -> Bool {
        guard let result = run(["property", "--set", argument]) else {
            return false
        }
        return result.exitCode == 0
    }

    private struct HidutilResult {
        let exitCode: Int32
        let stdout: String
    }

    /// Читает stdout, пока процесс жив: большой вывод не блокирует его.
    /// stderr идёт в пустоту. По истечении двух секунд процесс завершается
    /// принудительно, а результат считается неудачным.
    private func run(_ arguments: [String]) -> HidutilResult? {
        let process = Process()
        process.executableURL = executableURL
        process.arguments = arguments

        let output = Pipe()
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice

        do {
            try process.run()
        } catch {
            return nil
        }

        let deadline = DispatchTime.now() + .seconds(2)
        let descriptor = output.fileHandleForReading.fileDescriptor
        var stdoutClosed = false
        var outputData = Data()

        while process.isRunning {
            let now = DispatchTime.now()
            guard now < deadline else {
                process.terminate()
                // Даём процессу короткое время на завершение, чтобы объект
                // `Process` не ждал его неограниченно при освобождении.
                var waitedMs = 0
                while process.isRunning && waitedMs < 500 {
                    usleep(10_000)
                    waitedMs += 10
                }
                if process.isRunning {
                    kill(process.processIdentifier, SIGKILL)
                }
                return nil
            }
            if stdoutClosed {
                usleep(10_000)
                continue
            }

            let remainingMs = Int(
                (deadline.uptimeNanoseconds - now.uptimeNanoseconds) / 1_000_000
            )
            let sliceMs = max(1, min(50, remainingMs))
            var pollDescriptor = pollfd(
                fd: descriptor,
                events: Int16(POLLIN),
                revents: 0
            )
            let polled = poll(&pollDescriptor, 1, Int32(sliceMs))
            if polled < 0 {
                if errno == EINTR {
                    continue
                }
                break
            }
            if polled > 0 {
                let chunk = output.fileHandleForReading.availableData
                if chunk.isEmpty {
                    stdoutClosed = true
                } else {
                    outputData.append(chunk)
                }
            }
        }

        outputData.append(output.fileHandleForReading.readDataToEndOfFile())
        return HidutilResult(
            exitCode: process.terminationStatus,
            stdout: String(decoding: outputData, as: UTF8.self)
        )
    }
}

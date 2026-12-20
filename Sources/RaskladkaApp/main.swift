import Darwin
import Foundation
import AppKit

signal(SIGPIPE, SIG_IGN)

if CommandLine.arguments.count > 1 {
    exit(CLI.run(arguments: CommandLine.arguments))
}

// Точка входа приложения: без аргументов работает строка меню (FR-7.1).
MainActor.assumeIsolated {
    let application = NSApplication.shared
    application.setActivationPolicy(.accessory)

    let delegate = AppDelegate()
    application.delegate = delegate
    application.run()
}

exit(0)

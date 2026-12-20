import AppKit
import Foundation
import RaskladkaApplication
import SwiftUI

/// Окно журнала FR-7.8 (SwiftUI в `NSHostingController`).
@MainActor
final class JournalWindowController: NSObject {
    private let model: JournalModel
    private var window: NSWindow?
    private var timer: Timer?

    init(journal: EventJournal) {
        self.model = JournalModel(journal: journal)
        super.init()
    }

    func show() {
        model.refresh()

        if window == nil {
            let hosting = NSHostingController(rootView: JournalView(model: model))
            let window = NSWindow(contentViewController: hosting)
            window.title = "Raskladka — журнал"
            window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
            window.isReleasedWhenClosed = false
            window.setContentSize(NSSize(width: 680, height: 440))
            window.contentMinSize = NSSize(width: 480, height: 280)
            window.center()
            NotificationCenter.default.addObserver(
                self,
                selector: #selector(windowWillClose(_:)),
                name: NSWindow.willCloseNotification,
                object: window
            )
            self.window = window
        }

        startTimer()
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    @objc private func windowWillClose(_ notification: Notification) {
        stopTimer()
    }

    private func startTimer() {
        guard timer == nil else { return }
        let timer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.model.refresh()
            }
        }
        self.timer = timer
    }

    private func stopTimer() {
        timer?.invalidate()
        timer = nil
    }
}

// MARK: - Модель окна

@MainActor
final class JournalModel: ObservableObject {
    @Published private(set) var lines: [String] = []
    @Published private(set) var revision = 0

    private let journal: EventJournal

    init(journal: EventJournal) {
        self.journal = journal
    }

    func refresh() {
        let fresh = journal.entries().map { JournalText.line(for: $0) }
        // Без изменений список не трогаем: иначе прокрутка каждую секунду
        // уезжала бы вниз и сбрасывала выделение.
        guard fresh != lines else { return }
        lines = fresh
        revision += 1
    }

    func copyToPasteboard() {
        let text = journal.entries()
            .map { JournalText.line(for: $0) }
            .joined(separator: "\n")
        let pasteboard = NSPasteboard.general
        _ = pasteboard.clearContents()
        _ = pasteboard.setString(text, forType: .string)
    }

    func clear() {
        journal.clear()
        refresh()
    }
}

// MARK: - Вид

struct JournalView: View {
    @ObservedObject var model: JournalModel

    var body: some View {
        VStack(spacing: 0) {
            content
            Divider()
            footer
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
        }
        .frame(minWidth: 480, minHeight: 280)
    }

    @ViewBuilder
    private var content: some View {
        if model.lines.isEmpty {
            Text("Пока пусто: события появятся после нажатия клавиши исправления.")
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(20)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        ForEach(model.lines.indices, id: \.self) { index in
                            Text(model.lines[index])
                                .font(.system(.body, design: .monospaced))
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .id(index)
                        }
                    }
                    .padding(12)
                }
                .onAppear {
                    scrollToBottom(proxy)
                }
                .onChange(of: model.revision) { _, _ in
                    scrollToBottom(proxy)
                }
            }
        }
    }

    private var footer: some View {
        HStack(spacing: 12) {
            Text("Журнал живёт в памяти до выхода из программы. Текста в нём нет.")
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer()
            Button("Скопировать") {
                model.copyToPasteboard()
            }
            Button("Очистить") {
                model.clear()
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func scrollToBottom(_ proxy: ScrollViewProxy) {
        guard let last = model.lines.indices.last else { return }
        proxy.scrollTo(last, anchor: .bottom)
    }
}

import Foundation
import RaskladkaApplication
import RaskladkaDomain

/// Текущая раскладка по TIS. Читается только на главном потоке; с потока перехвата —
/// через ограниченное ожидание главной очереди.
///
/// Прочитанное значение тут же, на главном потоке, записывается в кэш. Уведомления
/// системы обрабатываются в той же очереди, поэтому более свежее значение не может
/// быть затёрто более старым: порядок записей в кэш совпадает с порядком чтений TIS.
public final class TISSystemLayoutProbe: SystemLayoutProbe, @unchecked Sendable {
    private let read: @Sendable () -> LayoutID?
    private let cache: CurrentLayoutCache
    private let queue: DispatchQueue
    private let call: SingleFlightQueueCall<LayoutID?>

    public convenience init(catalog: TISLayoutCatalog, cache: CurrentLayoutCache) {
        self.init(read: { catalog.currentLayoutID() }, cache: cache, queue: .main)
    }

    /// Для тестов: чтение и очередь подменяются.
    init(
        read: @escaping @Sendable () -> LayoutID?,
        cache: CurrentLayoutCache,
        queue: DispatchQueue
    ) {
        self.read = read
        self.cache = cache
        self.queue = queue
        self.call = SingleFlightQueueCall<LayoutID?>(queue: queue)
    }

    public func currentLayout(waitingUpToMs limit: Int) -> LayoutID? {
        if queue === DispatchQueue.main, Thread.isMainThread {
            return readAndRemember()
        }
        let result = call.run(limitMs: limit) { [self] in
            readAndRemember()
        }
        return result.flatMap { $0 }
    }

    /// Выполняется на своей очереди и после истечения предела ожидания тоже:
    /// значение прочитано сейчас, значит, для кэша оно свежее.
    private func readAndRemember() -> LayoutID? {
        let id = read()
        if let id {
            cache.set(id)
        }
        return id
    }
}

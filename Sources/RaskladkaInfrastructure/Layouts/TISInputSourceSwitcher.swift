import Carbon
import Foundation
import RaskladkaApplication
import RaskladkaDomain

/// Переключение системной раскладки через TIS.
public struct TISInputSourceSwitcher: InputSourceSwitcher {
    private let catalog: TISLayoutCatalog
    private let cache: CurrentLayoutCache?

    public init(
        catalog: TISLayoutCatalog = TISLayoutCatalog(),
        cache: CurrentLayoutCache? = nil
    ) {
        self.catalog = catalog
        self.cache = cache
    }

    public func select(_ id: LayoutID) -> Bool {
        guard let source = catalog.inputSource(for: id) else {
            return false
        }
        let box = TISInputSourceBox(source: source)
        // Кэш пишется там же, на главном потоке: между выбором источника и записью
        // не может вклиниться уведомление системы о более свежей смене.
        let cache = self.cache
        return MainThread.run {
            guard TISSelectInputSource(box.source) == noErr else { return false }
            cache?.set(id)
            return true
        }
    }
}

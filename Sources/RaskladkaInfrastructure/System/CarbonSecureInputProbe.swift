import Carbon
import Foundation
import RaskladkaApplication

/// Защищённый ввод: функция Carbon не потокобезопасна, поэтому только главный поток.
public struct CarbonSecureInputProbe: SecureInputProbe {
    public init() {}

    public func isSecureInputActive() -> Bool {
        MainThread.run {
            IsSecureEventInputEnabled()
        }
    }
}

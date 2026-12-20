import ApplicationServices
import Foundation

/// Как отнести ошибку AX к «не поддерживается» или «не получилось».
public enum AXErrorClass: Equatable, Sendable {
    case unsupported
    case failed
}

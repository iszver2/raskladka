import Foundation

/// Условия автопереключения раскладки над готовыми ответами проверки орфографии.
public enum AutoSwitchRule {
    /// Условия п. 5 проекта над готовыми ответами проверки орфографии.
    public static func shouldSwitch(
        typedCore: String,
        convertedCore: String,
        typedIsWord: Bool,
        convertedIsWord: Bool,
        convertedIsCommonShort: Bool
    ) -> Bool {
        typedCore.count >= 3
            && convertedCore.count >= 3
            && (convertedCore.count != 3 || convertedIsCommonShort)
            && WordScript.of(convertedCore) != nil
            && !convertedCore.contains("-")
            && isLowercaseOrCapitalized(convertedCore)
            && !typedIsWord
            && convertedIsWord
    }

    private static func isLowercaseOrCapitalized(_ text: String) -> Bool {
        if text == text.lowercased() {
            return true
        }
        guard let first = text.first, first.isUppercase else { return false }
        let rest = text.dropFirst()
        return !rest.isEmpty && rest.allSatisfy(\.isLowercase)
    }
}

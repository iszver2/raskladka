import AppKit
import Foundation

let checker = NSSpellChecker.shared
print("languages:", checker.availableLanguages.sorted().joined(separator: ","))
print("userPreferred:", checker.userPreferredLanguages)
print("automaticallyIdentifies:", checker.automaticallyIdentifiesLanguages)
let tag = NSSpellChecker.uniqueSpellDocumentTag()

func valid(_ word: String, _ lang: String) -> Bool {
    let r = checker.checkSpelling(of: word, startingAt: 0, language: lang, wrap: false,
                                  inSpellDocumentWithTag: tag, wordCount: nil)
    return r.location == NSNotFound
}
func correction(_ word: String, _ lang: String) -> String? {
    checker.correction(forWordRange: NSRange(location: 0, length: (word as NSString).length),
                       in: word, language: lang, inSpellDocumentWithTag: tag)
}
func guesses(_ word: String, _ lang: String) -> [String] {
    checker.guesses(forWordRange: NSRange(location: 0, length: (word as NSString).length),
                    in: word, language: lang, inSpellDocumentWithTag: tag) ?? []
}

let ru = ["привет", "попросл", "попросил", "превет", "симпотичный", "агенство", "еще", "ещё", "ее", "елка", "ёлка",
          "все", "ghbdtn", "руддщ", "в", "я", "ч", "о", "ну", "молокоо", "чтото", "сдесь", "вобще", "програма",
          "Москва", "москва", "деплой", "коммит", "Знайка", "ыыы", "щзшщ", "прив", "хз", "норм", "спс"]
print("== ru")
for w in ru {
    let t0 = DispatchTime.now()
    let v = valid(w, "ru")
    let c = correction(w, "ru")
    let g = v ? [] : Array(guesses(w, "ru").prefix(4))
    let ms = Double(DispatchTime.now().uptimeNanoseconds - t0.uptimeNanoseconds) / 1e6
    print("\(w)\tvalid=\(v)\tcorrection=\(c ?? "-")\tguesses=\(g)\t\(String(format: "%.1f", ms)) ms")
}
let en = ["hello", "helo", "teh", "recieve", "ghbdtn", "руддщ", "d", "z", "j", "x", "i", "a", "ye", "yf", "git", "kubectl",
          "ok", "Ghbdtn", "world", "wrold", "definately", "plz", "thx", "api", "json", "macOS"]
print("== en")
for w in en {
    let t0 = DispatchTime.now()
    let v = valid(w, "en")
    let c = correction(w, "en")
    let g = v ? [] : Array(guesses(w, "en").prefix(4))
    let ms = Double(DispatchTime.now().uptimeNanoseconds - t0.uptimeNanoseconds) / 1e6
    print("\(w)\tvalid=\(v)\tcorrection=\(c ?? "-")\tguesses=\(g)\t\(String(format: "%.1f", ms)) ms")
}
// Фоновый поток
let sem = DispatchSemaphore(value: 0)
DispatchQueue.global().async {
    let t0 = DispatchTime.now()
    var n = 0
    for _ in 0..<200 { if valid("привет", "ru") { n += 1 }; _ = valid("ghbdtn", "ru") }
    let ms = Double(DispatchTime.now().uptimeNanoseconds - t0.uptimeNanoseconds) / 1e6
    print("background thread: 400 checks, valid=\(n), \(String(format: "%.1f", ms)) ms total, isMain=\(Thread.isMainThread)")
    print("bg correction:", correction("попросл", "ru") ?? "-")
    sem.signal()
}
sem.wait()

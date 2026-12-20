import Carbon
import Foundation

func prop<T>(_ src: TISInputSource, _ key: CFString, _ type: T.Type) -> T? {
    guard let p = TISGetInputSourceProperty(src, key) else { return nil }
    return Unmanaged<AnyObject>.fromOpaque(p).takeUnretainedValue() as? T
}
let wanted = Set(CommandLine.arguments.dropFirst())
let filter = [kTISPropertyInputSourceType as String: kTISTypeKeyboardLayout as String] as CFDictionary
guard let list = TISCreateInputSourceList(filter, true)?.takeRetainedValue() as? [TISInputSource] else { print("NO LIST"); exit(1) }
FileHandle.standardError.write("sources: \(list.count)\n".data(using: .utf8)!)
if let cur = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue() {
    FileHandle.standardError.write("current: \(prop(cur, kTISPropertyInputSourceID, String.self) ?? "?")\n".data(using: .utf8)!)
}
let levels: [(String, UInt32)] = [("plain", 0), ("shift", UInt32(shiftKey)), ("caps", UInt32(alphaLock)), ("shiftCaps", UInt32(shiftKey | alphaLock)), ("option", UInt32(optionKey)), ("optionShift", UInt32(optionKey | shiftKey))]
var out: [[String: Any]] = []
for src in list {
    guard let id = prop(src, kTISPropertyInputSourceID, String.self), wanted.isEmpty || wanted.contains(id) else { continue }
    guard let data = prop(src, kTISPropertyUnicodeKeyLayoutData, NSData.self) else { continue }
    let name = prop(src, kTISPropertyLocalizedName, String.self) ?? ""
    let langs = prop(src, kTISPropertyInputSourceLanguages, [String].self) ?? []
    let ptr = data.bytes.assumingMemoryBound(to: UCKeyboardLayout.self)
    var keys: [String: [String: String]] = [:]
    var dead: [String: [String]] = [:]
    for kc in 0...50 {
        if [36, 48, 49, 51].contains(kc) { continue }
        var per: [String: String] = [:]
        for (lname, mods) in levels {
            var deadState: UInt32 = 0
            var len = 0
            var chars = [UniChar](repeating: 0, count: 8)
            let st = UCKeyTranslate(ptr, UInt16(kc), UInt16(kUCKeyActionDown), (mods >> 8) & 0xFF, UInt32(LMGetKbdType()), 0, &deadState, 8, &len, &chars)
            if st == noErr {
                if deadState != 0 { dead["\(kc)", default: []].append(lname) }
                else if len > 0 { per[lname] = String(utf16CodeUnits: chars, count: len) }
            }
        }
        keys["\(kc)"] = per
    }
    out.append(["id": id, "name": name, "languages": langs, "keys": keys, "deadKeys": dead])
}
let json = try JSONSerialization.data(withJSONObject: out, options: [.prettyPrinted, .sortedKeys])
FileHandle.standardOutput.write(json)

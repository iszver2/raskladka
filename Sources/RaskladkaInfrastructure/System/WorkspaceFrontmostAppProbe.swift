import AppKit
import Foundation
import RaskladkaApplication

/// Активная программа через `NSWorkspace`.
public struct WorkspaceFrontmostAppProbe: FrontmostAppProbe {
    public init() {}

    public func frontmostBundleID() -> String? {
        MainThread.run {
            NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        }
    }
}

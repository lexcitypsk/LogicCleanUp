import Foundation

public enum LCXDebug {
    /// Подробный журнал: LCX_VERBOSE=1
    public static var verbose: Bool {
        ProcessInfo.processInfo.environment["LCX_VERBOSE"] == "1"
    }
}

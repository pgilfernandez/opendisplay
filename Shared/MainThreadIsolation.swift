#if os(macOS)
import Foundation

/// Synchronous bridge for APIs explicitly configured to call back on the main
/// queue. Like MainActor.assumeIsolated, with support for the Swift 5.7 toolchain.
enum MainThreadIsolation {
    static func run(_ body: @MainActor () -> Void) {
        dispatchPrecondition(condition: .onQueue(.main))
        withoutActuallyEscaping(body) { isolated in
            unsafeBitCast(isolated, to: (() -> Void).self)()
        }
    }
}
#endif

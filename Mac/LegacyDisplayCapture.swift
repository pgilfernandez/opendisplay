import CoreGraphics
import CoreVideo
import IOSurface
import Foundation

/// Compatibility path for Monterey systems where SCK starts successfully but
/// delivers no samples. Frames retain their IOSurface until encoding/replay ends.
final class LegacyDisplayCapture {
    private let stream: CGDisplayStream

    init(displayID: CGDirectDisplayID, width: Int, height: Int, showsCursor: Bool,
         framesPerSecond: Int, queue: DispatchQueue,
         onStopped: @escaping () -> Void,
         onFrame: @escaping (CVPixelBuffer) -> Void) throws {
        let lifetime = StreamLifetime()
        let properties: [CFString: Any] = [
            CGDisplayStream.showCursor: showsCursor,
            CGDisplayStream.minimumFrameTime: 1.0 / Double(framesPerSecond),
            CGDisplayStream.queueDepth: 8,
        ]
        guard let stream = CGDisplayStream(dispatchQueueDisplay: displayID,
            outputWidth: width, outputHeight: height,
            pixelFormat: Int32(kCVPixelFormatType_32BGRA),
            properties: properties as CFDictionary, queue: queue,
            handler: { status, _, surface, _ in
                if status == .stopped {
                    lifetime.stream = nil
                    onStopped()
                    return
                }
                guard status == .frameComplete, let surface else { return }
                let lease = SurfaceLease(surface)
                var unmanagedPixel: Unmanaged<CVPixelBuffer>?
                let result = CVPixelBufferCreateWithIOSurface(kCFAllocatorDefault, surface, nil, &unmanagedPixel)
                guard result == kCVReturnSuccess, let pixel = unmanagedPixel?.takeRetainedValue() else { return }
                // CVPixelBuffer retains the lease, including while cached for
                // static-screen replay. Retaining IOSurface alone isn't enough
                // to prevent CGDisplayStream reusing the underlying storage.
                CVBufferSetAttachment(pixel, "OpenDisplay.surfaceLease" as CFString,
                                      lease, .shouldNotPropagate)
                onFrame(pixel)
            }) else {
            throw NSError(domain: "LegacyDisplayCapture", code: 1,
                          userInfo: [NSLocalizedDescriptionKey: "Could not create the Monterey display capture stream"])
        }
        self.stream = stream
        // CGDisplayStream must remain alive until its stopped callback arrives.
        lifetime.stream = stream
        let result = stream.start()
        guard result == .success else {
            lifetime.stream = nil
            throw NSError(domain: "LegacyDisplayCapture", code: Int(result.rawValue),
                          userInfo: [NSLocalizedDescriptionKey: "Could not start the Monterey display capture stream"])
        }
    }

    func stop() { stream.stop() }
    deinit { stream.stop() }

    private final class StreamLifetime {
        var stream: CGDisplayStream?
    }

    private final class SurfaceLease: NSObject {
        private let surface: IOSurfaceRef
        init(_ surface: IOSurfaceRef) {
            self.surface = surface
            super.init()
            IOSurfaceIncrementUseCount(surface)
        }
        deinit { IOSurfaceDecrementUseCount(surface) }
    }
}

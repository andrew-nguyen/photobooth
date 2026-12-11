import CoreImage
import Foundation
import os
import Testing
@testable import Photobooth

/// The camera reads its frame handler once per frame. Reading it must not wrap it in another
/// layer each time: on the iPad that grew the call chain by a level per frame until the camera
/// thread ran out of stack after a few minutes.
struct CameraFrameHandlerTests {
    /// Stack depth seen inside the handler when it is called after `reads` reads of `onFrame`.
    private func handlerDepth(afterReads reads: Int) -> Int {
        let source = CameraFrameSource()
        let depth = OSAllocatedUnfairLock(initialState: 0)
        source.onFrame = { _ in depth.withLock { $0 = Thread.callStackReturnAddresses.count } }
        for _ in 0..<reads { _ = source.onFrame }
        source.onFrame?(SourceFrame(image: CIImage.empty(), timestamp: 0))
        return depth.withLock { $0 }
    }

    @Test func readingTheHandlerDoesNotDeepenItsCallChain() {
        let baseline = handlerDepth(afterReads: 1)
        #expect(baseline > 0)
        #expect(handlerDepth(afterReads: 300) == baseline)
    }
}

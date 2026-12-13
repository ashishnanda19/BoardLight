import AVFoundation
import XCTest

/// Writes a small movie with a frame only when the board changes, as screen recording does.
func writeBoardMovie(to url: URL, seconds: Double, changes: [(Double, [(x: Int, y: Int, w: Int, h: Int)], wipe: Bool)]) async throws {
    let width = 640, height = 360
    let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
    let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
        AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: width, AVVideoHeightKey: height,
    ])
    let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
        kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
        kCVPixelBufferWidthKey as String: width, kCVPixelBufferHeightKey as String: height,
    ])
    writer.add(input)
    XCTAssertTrue(writer.startWriting())
    writer.startSession(atSourceTime: .zero)

    var marks: [(x: Int, y: Int, w: Int, h: Int)] = []
    func append(_ time: Double) async throws {
        while !input.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(5)) }
        var buffer: CVPixelBuffer?
        CVPixelBufferPoolCreatePixelBuffer(nil, adaptor.pixelBufferPool!, &buffer)
        CVPixelBufferLockBaseAddress(buffer!, [])
        let context = CGContext(data: CVPixelBufferGetBaseAddress(buffer!), width: width, height: height,
                                bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(buffer!),
                                space: CGColorSpaceCreateDeviceRGB(),
                                bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
        context.setFillColor(CGColor(gray: 0.97, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.setFillColor(CGColor(gray: 0.08, alpha: 1))
        for mark in marks { context.fill(CGRect(x: mark.x, y: height - mark.y - mark.h, width: mark.w, height: mark.h)) }
        CVPixelBufferUnlockBaseAddress(buffer!, [])
        XCTAssertTrue(adaptor.append(buffer!, withPresentationTime: CMTime(seconds: time, preferredTimescale: 600)))
    }

    try await append(0)
    for change in changes {
        if change.wipe { marks = [] }
        marks += change.1
        try await append(change.0)
    }
    try await append(seconds)
    input.markAsFinished()
    await writer.finishWriting()
    XCTAssertEqual(writer.status, .completed)
}


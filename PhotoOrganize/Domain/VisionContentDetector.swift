import CoreML
import Foundation
import ImageIO
import Vision

enum VisionContentDetector {
    /// Rasterize RGB/gray source formats into bounded BGRA8. This also avoids
    /// platform-dependent preprocessing of 24-bit and grayscale PNG previews.
    static func normalized(_ source: CGImage) -> CGImage? {
        let ratio = min(1, 768 / Double(max(source.width, source.height)))
        let width = max(1, Int(Double(source.width) * ratio)), height = max(1, Int(Double(source.height) * ratio))
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                  space: space, bitmapInfo: CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue) else { return nil }
        context.draw(source, in: CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()
    }

    static func configure(_ requests: [VNRequest]) throws {
        #if targetEnvironment(simulator)
        // iOS 17+ replacement for usesCPUOnly. Keep explicit choices within the
        // devices each request advertises, rather than asking for a missing ANE.
        // https://developer.apple.com/documentation/vision/vnrequest/supportedcomputestagedevices
        for request in requests {
            for (stage, devices) in try request.supportedComputeStageDevices {
                if let cpu = devices.first(where: { if case .cpu = $0 { return true }; return false }) {
                    request.setComputeDevice(cpu, for: stage)
                }
            }
        }
        #endif
    }

    static func classify(_ source: CGImage, orientation: CGImagePropertyOrientation = .up) async -> PhotoContentClassification? {
        guard let cgImage = Self.normalized(source) else { return nil }
        // Public, on-device APIs supported by the deployment target (iOS 18).
        // https://developer.apple.com/documentation/vision/vndetectfacerectanglesrequest
        // https://developer.apple.com/documentation/vision/vndetecthumanrectanglesrequest
        let faces = VNDetectFaceRectanglesRequest(); faces.revision = VNDetectFaceRectanglesRequestRevision3
        let humans = VNDetectHumanRectanglesRequest(); humans.revision = VNDetectHumanRectanglesRequestRevision2
        humans.upperBodyOnly = true
        let animals = VNRecognizeAnimalsRequest(); animals.revision = VNRecognizeAnimalsRequestRevision2
        let labels = VNClassifyImageRequest(); labels.revision = VNClassifyImageRequestRevision2
        // Text rectangles locate writing without retaining or transcribing its contents.
        // https://developer.apple.com/documentation/vision/vndetecttextrectanglesrequest
        let text = VNDetectTextRectanglesRequest(); text.revision = VNDetectTextRectanglesRequestRevision1
        let requests: [VNRequest] = [faces, humans, animals, labels, text]
        do { try Self.configure(requests) } catch { return nil }
        return await withTaskCancellationHandler {
            guard !Task.isCancelled else { return nil }
            return autoreleasepool {
                do {
                    let handler = VNImageRequestHandler(cgImage: cgImage, orientation: orientation, options: [:])
                    try handler.perform(requests)
                    guard !Task.isCancelled else { return nil }
                    // If any request fails, the whole image stays unclassified.
                    // Only a successful face AND human check can mean “not detected”.
                    let scores = Dictionary((labels.results ?? []).map { ($0.identifier, $0.confidence) }, uniquingKeysWith: max)
                    let petScores = (animals.results ?? []).flatMap { observation in
                        observation.labels.filter { $0.identifier == "Cat" || $0.identifier == "Dog" }.map(\.confidence)
                    }
                    return PhotoContentRules.classify(faceConfidences: (faces.results ?? []).map(\.confidence),
                        humanConfidences: (humans.results ?? []).map(\.confidence), petConfidences: petScores,
                        labels: scores, textRegionAreas: (text.results ?? []).map { Double($0.boundingBox.width * $0.boundingBox.height) })
                } catch { return nil }
            }
        } onCancel: { for request in requests { request.cancel() } }
    }
}


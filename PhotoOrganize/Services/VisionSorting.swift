import UIKit
import Vision

struct FaceSample: Identifiable, Sendable {
    var id: Int
    var bounds: CGRect // normalized, top left
    var image: CGImage
    var quality: Float?
}

struct ShotQuality: Sendable {
    let sharpness: Double
    let face: Float?
    let position: CGRect?

    enum Signal { case face, detail }
    static func recommendation(_ scores: [String: Self]) -> (id: String, signal: Signal)? {
        guard scores.count >= 2 else { return nil }
        if let first = scores.values.first?.position, scores.values.allSatisfy({ score in
            guard let r = score.position, score.face != nil else { return false }
            return abs(first.midX-r.midX) < 0.14 && abs(first.midY-r.midY) < 0.14 &&
                min(first.width,r.width) > max(first.width,r.width) * 0.65
        }) {
            let ranked = scores.sorted { ($0.value.face ?? 0) > ($1.value.face ?? 0) }
            if (ranked[0].value.face ?? 0) - (ranked[1].value.face ?? 0) >= 0.12 {
                return (ranked[0].key, .face)
            }
        }
        let ranked = scores.sorted { $0.value.sharpness > $1.value.sharpness }
        guard ranked[0].value.sharpness > max(12, ranked[1].value.sharpness * 1.4) else { return nil }
        return (ranked[0].key, .detail)
    }
}

/// Serial, on demand only. No network, persistent face descriptors or full-size decoding.
actor VisionSorting {
    static let shared = VisionSorting()
    private static func upright(_ image: UIImage) -> CGImage? {
        guard let cg = image.cgImage else { return nil }
        if image.imageOrientation == .up, max(cg.width, cg.height) <= 768 { return cg }
        let size = image.size
        guard min(size.width, size.height) > 0 else { return nil }
        let scale = min(768 / max(size.width, size.height), image.scale)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: size.width * scale, height: size.height * scale), format: format)
        let rect = CGRect(origin: .zero, size: CGSize(width: size.width * scale, height: size.height * scale))
        return renderer.image { _ in image.draw(in: rect) }.cgImage
    }

    private static func detect(_ image: CGImage) -> [FaceSample] {
        let request = VNDetectFaceCaptureQualityRequest()
        do {
            try VisionContentDetector.configure([request])
            try VNImageRequestHandler(cgImage: image).perform([request])
        } catch { return [] }
        let size = CGSize(width: image.width, height: image.height)
        return (request.results ?? []).sorted { $0.boundingBox.midX < $1.boundingBox.midX }
            .enumerated().compactMap { i, observation in
                let box = observation.boundingBox
                let rect = CGRect(x: box.minX, y: 1-box.maxY, width: box.width, height: box.height)
                let pixels = rect.applying(.init(scaleX: size.width, y: size.height)).integral
                guard min(pixels.width,pixels.height) >= 24, let crop = image.cropping(to: pixels) else { return nil }
                return FaceSample(id: i, bounds: rect, image: crop, quality: observation.faceCaptureQuality)
            }
    }

    func faces(in image: UIImage) -> [FaceSample] {
        autoreleasepool { Self.upright(image).map(Self.detect) ?? [] }
    }

    func assess(_ image: UIImage) -> ShotQuality? {
        autoreleasepool {
            guard !Task.isCancelled, let cg = Self.upright(image), min(cg.width,cg.height) >= 100 else { return nil }
            let w = 192, h = max(3, min(384, w * cg.height / cg.width))
            var bytes = [UInt8](repeating: 0, count: w*h)
            let ok = bytes.withUnsafeMutableBytes { raw -> Bool in
                guard let ctx = CGContext(data: raw.baseAddress, width: w, height: h, bitsPerComponent: 8,
                    bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
                ctx.interpolationQuality = .high
                ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
                return true
            }
            guard ok else { return nil }
            var energy: Double = 0
            for y in 1..<(h-1) {
                for x in 1..<(w-1) {
                    let i = y*w+x
                    let a = Int(bytes[i-1])+Int(bytes[i+1])
                    let b = Int(bytes[i-w])+Int(bytes[i+w])
                    let edge = Double(a + b - 4*Int(bytes[i]))
                    energy += edge*edge
                }
            }
            let faces = Self.detect(cg)
            let face = faces.count == 1 ? faces.first : nil
            return ShotQuality(sharpness: energy / Double((w-2)*(h-2)), face: face?.quality, position: face?.bounds)
        }
    }
}

enum SortingEnergy {
    static var permitsAnalysis: Bool {
        let process = ProcessInfo.processInfo
        return !process.isLowPowerModeEnabled && process.thermalState.rawValue < ProcessInfo.ThermalState.serious.rawValue
    }
}

extension VisionSorting {
    // Query-local descriptors, used only for ranking suggestions. A crop is
    // visually similar, never proof of identity. Only a user writes a name.
    struct Reference: @unchecked Sendable {
        fileprivate let feature: VNFeaturePrintObservation
    }

    func reference(for sample: FaceSample) -> Reference? {
        PhotoKitAnalysisResources.makeFeature(from: UIImage(cgImage: sample.image)).map(Reference.init)
    }

    func closest(to reference: Reference, in image: UIImage) -> (FaceSample, Float)? {
        guard !Task.isCancelled else { return nil }
        let target = reference.feature
        var best: (FaceSample, Float)?
        for face in faces(in: image).prefix(8) {
            guard !Task.isCancelled,
                  let feature = PhotoKitAnalysisResources.makeFeature(from: UIImage(cgImage: face.image)) else { continue }
            var distance: Float = 0
            guard (try? feature.computeDistance(&distance, to: target)) != nil, distance.isFinite,
                  distance < (best?.1 ?? 0.85) else { continue }
            best = (face, distance)
        }
        return best
    }
}

/// Volatile and bounded. Keys include both the library and asset revision.
actor HighlightScorer {
    static let shared = HighlightScorer()
    struct Key: Hashable, Sendable {
        let id: String
        let modified: Date?
        let epoch: UUID
    }
    struct Score: Sendable {
        let value: Float
        let utility: Bool
    }
    private var cache = [Key: Score]()

    func cached(_ key: Key) -> Score? { cache[key] }

    func score(_ image: UIImage, key: Key) -> Score? {
        if let value = cache[key] { return value }
        guard !Task.isCancelled, SortingEnergy.permitsAnalysis, let cg = image.cgImage else { return nil }
        return autoreleasepool {
            let request = VNCalculateImageAestheticsScoresRequest()
            request.preferBackgroundProcessing = true
            // Simulator runtimes have no ANE: like every other Vision request here,
            // this one only runs on an explicit CPU compute device.
            do { try VisionContentDetector.configure([request]) }
            catch { return nil }
            do { try VNImageRequestHandler(cgImage: cg, options: [:]).perform([request]) }
            catch { return nil }
            guard let observation = request.results?.first, !Task.isCancelled else { return nil }
            let result = Score(value: observation.overallScore, utility: observation.isUtility)
            if cache.count >= 128 { cache.removeAll(keepingCapacity: true) }
            cache[key] = result
            return result
        }
    }
}

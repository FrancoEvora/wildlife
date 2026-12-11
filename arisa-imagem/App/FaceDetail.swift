import CoreImage
import UIKit
import Vision

/// Rectangles in this file are measured from the upper left of an upright CGImage.
enum FaceDetail {
    struct Result {
        let image: CGImage
        let count: Int
        let detected: Int
    }

    private static func raster(_ size: CGSize, opaque: Bool = true,
                               _ draw: (CGContext) -> Void) -> CGImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = opaque
        format.preferredRange = .standard
        return UIGraphicsImageRenderer(size: size, format: format).image {
            $0.cgContext.interpolationQuality = .high
            draw($0.cgContext)
        }.cgImage!
    }

    static func resized(_ image: CGImage, side: Int) -> CGImage {
        let size = CGSize(width: side, height: side)
        return raster(size) { _ in UIImage(cgImage: image).draw(in: CGRect(origin: .zero, size: size)) }
    }

    private static func rectangles(_ image: CGImage) -> [CGRect] {
        let width = CGFloat(image.width), height = CGFloat(image.height)
        let request = VNDetectFaceRectanglesRequest()
        let handler = VNImageRequestHandler(cgImage: image, orientation: .up, options: [:])
        if (try? handler.perform([request])) != nil, let faces = request.results, !faces.isEmpty {
            return faces.map {
                let box = $0.boundingBox
                return CGRect(x: box.minX * width, y: (1 - box.maxY) * height,
                              width: box.width * width, height: box.height * height)
            }
        }
        let detector = CIDetector(ofType: CIDetectorTypeFace, context: nil,
                                  options: [CIDetectorAccuracy: CIDetectorAccuracyHigh])
        return (detector?.features(in: CIImage(cgImage: image)) ?? []).compactMap { feature in
            guard let face = feature as? CIFaceFeature else { return nil }
            let box = face.bounds
            return CGRect(x: box.minX, y: height - box.maxY, width: box.width, height: box.height)
        }
    }

    static func faces(in image: CGImage) -> [CGRect] {
        let side = CGFloat(image.width)
        var boxes = [CGRect]()
        // Overlapping tiles increase the apparent size of distant faces in group shots.
        let regions = [CGRect(x: 0, y: 0, width: side, height: side)] +
            [0.0, 0.4].flatMap { y in
                [0.0, 0.4].map { x in CGRect(x: x*side, y: y*side, width: 0.6*side, height: 0.6*side) }
            }
        for region in regions {
            let tile = region.integral
            guard let slice = image.cropping(to: tile) else { continue }
            let factor = CGFloat(slice.width) / 768
            for box in rectangles(resized(slice, side: 768)) {
                let mapped = CGRect(x: tile.minX + box.minX * factor, y: tile.minY + box.minY * factor,
                                    width: box.width * factor, height: box.height * factor)
                if mapped.width >= 11 && !boxes.contains(where: { old in
                    old.contains(CGPoint(x: mapped.midX, y: mapped.midY)) ||
                    mapped.contains(CGPoint(x: old.midX, y: old.midY))
                }) { boxes.append(mapped) }
            }
        }
        return boxes.sorted { $0.width > $1.width }
    }

    private struct Patch {
        let image: CGImage
        let destination: CGRect
    }

    private static func crop(around face: CGRect, in image: CGImage) -> CGRect {
        let imageSide = CGFloat(min(image.width, image.height))
        let side = min(imageSide, max(48, ceil(max(face.width, face.height) * 2.12)))
        return CGRect(x: min(imageSide-side, max(0, floor(face.midX-side/2))),
                      y: min(imageSide-side, max(0, floor(face.midY-side/2))),
                      width: side, height: side)
    }

    static func shouldRefine(_ face: CGRect, in bounds: CGRect) -> Bool {
        let span = max(face.width, face.height)
        let padding = span * 0.4
        return span <= min(bounds.width, bounds.height) * 0.2 &&
            bounds.contains(face.insetBy(dx: -padding, dy: -padding))
    }

    private static func makePatch(_ enhanced: CGImage, originalFace: CGRect, crop: CGRect) -> Patch? {
        let scale = 512 / crop.width
        let target = CGRect(x: (originalFace.minX-crop.minX)*scale, y: (originalFace.minY-crop.minY)*scale,
                            width: originalFace.width*scale, height: originalFace.height*scale)
        guard let matched = rectangles(enhanced).filter({ box in
            target.insetBy(dx: -0.30*target.width, dy: -0.30*target.height).contains(CGPoint(x: box.midX,y: box.midY))
                && (0.68...1.45).contains(box.width / target.width)
        }).min(by: { a, b in
            hypot(a.midX-target.midX, a.midY-target.midY) < hypot(b.midX-target.midX, b.midY-target.midY)
        }) else { return nil }
        let fit = originalFace.width / matched.width
        let destination = CGRect(x: originalFace.midX - matched.midX*fit,
                                 y: originalFace.midY - matched.midY*fit, width: 512*fit, height: 512*fit)
        let canvas = CGRect(x: 0, y: 0, width: enhanced.width, height: enhanced.height)
        let radiusX = matched.width * 0.72, radiusY = matched.height * 0.78
        let ellipse = CGRect(x: matched.midX - radiusX, y: matched.midY - radiusY,
                             width: radiusX * 2, height: radiusY * 2)
        guard canvas.insetBy(dx: 1, dy: 1).contains(ellipse) else { return nil }
        let mask = raster(canvas.size, opaque: false) { ctx in
            let colors = [UIColor.white.cgColor, UIColor.white.cgColor, UIColor.white.withAlphaComponent(0).cgColor]
            let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors as CFArray,
                                      locations: [0, 0.74, 1])!
            ctx.translateBy(x: matched.midX, y: matched.midY)
            ctx.scaleBy(x: radiusX, y: radiusY)
            ctx.drawRadialGradient(gradient, startCenter: .zero, startRadius: 0, endCenter: .zero, endRadius: 1,
                                   options: [])
        }
        let pixels = raster(canvas.size, opaque: false) { _ in
            UIImage(cgImage: enhanced).draw(in: canvas)
            UIImage(cgImage: mask).draw(in: canvas, blendMode: .destinationIn, alpha: 1)
        }
        return Patch(image: pixels, destination: destination)
    }

    static func apply(to image: CGImage, resources: URL, seed: UInt32,
                      progress: (String, Double?) -> Void) throws -> Result {
        let bounds = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        let subjects = faces(in: image).filter { shouldRefine($0, in: bounds) }
        var patches = [Patch]()
        for (index, face) in subjects.enumerated() {
            try Task.checkCancellation()
            let area = crop(around: face, in: image)
            guard let cut = image.cropping(to: area) else { continue }
            let text = "Close-up photograph of one human face, natural eyes, individual eyelids, anatomically accurate nose and lips, subtle skin texture, faithful expression, realistic portrait photography"
            let enhanced = try DiffusionEngine.generate(prompt: text, steps: 32, seed: seed &+ UInt32(index),
                                                        resources: resources, faceInput: resized(cut, side: 512)) { step, total in
                progress("Refinando rosto \(index + 1) de \(subjects.count)", Double(step)/Double(total))
            }
            if let patch = makePatch(enhanced, originalFace: face, crop: area) { patches.append(patch) }
        }
        try Task.checkCancellation()
        guard !patches.isEmpty else { return Result(image: image, count: 0, detected: subjects.count) }
        // Preserve the refined pixels at export. The scene outside the masks is only resampled.
        let factor: CGFloat = 4
        let scene = CGSize(width: image.width, height: image.height)
        let output = raster(CGSize(width: scene.width*factor, height: scene.height*factor)) { ctx in
            ctx.scaleBy(x: factor, y: factor)
            UIImage(cgImage: image).draw(in: CGRect(origin: .zero, size: scene))
            for patch in patches { UIImage(cgImage: patch.image).draw(in: patch.destination) }
        }
        return Result(image: output, count: patches.count, detected: subjects.count)
    }
}

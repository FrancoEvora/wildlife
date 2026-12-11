import CoreGraphics
import Vision

struct FramingCheck {
    let score: Int
    var passed: Bool { score == 3 }

    static func inspect(_ image: CGImage) -> FramingCheck {
        let request = VNDetectHumanBodyPoseRequest()
        guard (try? VNImageRequestHandler(cgImage: image).perform([request])) != nil,
              let observations = request.results else { return .init(score: 0) }
        let scores = observations.compactMap { body -> Int? in
            guard let joints = try? body.recognizedPoints(.all) else { return nil }
            func inside(_ name: VNHumanBodyPoseObservation.JointName, head: Bool = false) -> Bool {
                guard let p = joints[name], p.confidence >= 0.25 else { return false }
                return (0.025...0.975).contains(p.location.x) && p.location.y > 0.045 && p.location.y < (head ? 0.93 : 0.97)
            }
            return [inside(.nose, head: true) || inside(.leftEar, head: true) || inside(.rightEar, head: true),
                    inside(.leftAnkle), inside(.rightAnkle)].filter { $0 }.count
        }
        return .init(score: scores.min() ?? 0)
    }
}

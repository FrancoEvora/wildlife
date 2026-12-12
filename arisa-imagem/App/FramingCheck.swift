import CoreGraphics
import Vision

struct FramingCheck {
    let score: Int
    var standing = false
    var passed: Bool { score == 3 }

    /// Counts confident extras only. An occluded hand or a face in profile is valid.
    static func extraFeatures(in image: CGImage) -> Int {
        let faces = VNDetectFaceRectanglesRequest()
        let hands = VNDetectHumanHandPoseRequest()
        hands.maximumHandCount = 4
        let handler = VNImageRequestHandler(cgImage: image)
        let faceCount: Int
        if (try? handler.perform([faces])) != nil {
            faceCount = faces.results?.filter { $0.confidence >= 0.7 && $0.boundingBox.width >= 0.055 }.count ?? 0
        } else { faceCount = 0 }
        let handCount: Int
        if (try? handler.perform([hands])) != nil {
            handCount = hands.results?.filter { hand in
                guard let points = try? hand.recognizedPoints(.all) else { return false }
                return points.values.filter { $0.confidence >= 0.55 }.count >= 7
            }.count ?? 0
        } else { handCount = 0 }
        return max(0, faceCount - 1) + max(0, handCount - 2)
    }

    static func inspect(_ image: CGImage) -> FramingCheck {
        let request = VNDetectHumanBodyPoseRequest()
        guard (try? VNImageRequestHandler(cgImage: image).perform([request])) != nil,
              let observations = request.results else { return .init(score: 0) }
        let scores = observations.compactMap { body -> FramingCheck? in
            guard let joints = try? body.recognizedPoints(.all) else { return nil }
            func inside(_ name: VNHumanBodyPoseObservation.JointName, head: Bool = false) -> Bool {
                guard let p = joints[name], p.confidence >= 0.25 else { return false }
                return (0.025...0.975).contains(p.location.x) && p.location.y > 0.045 && p.location.y < (head ? 0.93 : 0.97)
            }
            func straightLeg(_ hip: VNHumanBodyPoseObservation.JointName, _ knee: VNHumanBodyPoseObservation.JointName, _ ankle: VNHumanBodyPoseObservation.JointName) -> Bool {
                guard let h = joints[hip], let k = joints[knee], let a = joints[ankle],
                      [h,k,a].allSatisfy({ $0.confidence >= 0.35 }) else { return false }
                let dy1 = h.location.y - k.location.y, dy2 = k.location.y - a.location.y
                return dy1 > 0.055 && dy2 > 0.055 && abs(h.location.x - k.location.x) < 0.85 * dy1 && abs(k.location.x - a.location.x) < dy2
            }
            let upright = straightLeg(.leftHip, .leftKnee, .leftAnkle) || straightLeg(.rightHip, .rightKnee, .rightAnkle)
            let count = [inside(.nose, head: true) || inside(.leftEar, head: true) || inside(.rightEar, head: true),
                    inside(.leftAnkle), inside(.rightAnkle)].filter { $0 }.count
            return .init(score: count, standing: upright)
        }
        return .init(score: scores.map(\.score).min() ?? 0, standing: !scores.isEmpty && scores.allSatisfy(\.standing))
    }
}

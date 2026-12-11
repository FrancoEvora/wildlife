import Foundation
import UIKit
import XCTest
@testable import ArisaImagem

final class GalleryRenderTests: XCTestCase {
    func testRenderStudy() async throws {
        let fm = FileManager.default
        let package = try ModelPackage.standard()
        _ = try await package.photoPackage.download { _, _ in }
        let studio = await MainActor.run { Studio(packageOverride: package) }
        await MainActor.run {
            studio.engine = .free
            studio.freeStyle = .photograph
            studio.prompt = "Full body studio photograph, one nude adult woman standing barefoot on a warm gray studio floor, brown hair tied back, relaxed upright pose, front view, hands resting naturally at her sides. Distant camera, head to toe, both bare feet fully visible, generous space around the entire figure, soft window light, seamless gray backdrop."
            studio.seedInput = "172203"
            studio.steps = 25
            studio.refineFaces = true
            studio.generate()
        }
        while await studio.busy {
            try await Task.sleep(nanoseconds: 250_000_000)
        }
        let (result, failure) = await MainActor.run { (studio.artwork, studio.message) }
        let artwork = try XCTUnwrap(result, failure ?? "No artwork returned")
        XCTAssertEqual(artwork.modelName, "Realistic Vision 5.1")
        let pixels = try XCTUnwrap(UIImage(cgImage: artwork.image).pngData())
        let documents = try fm.url(for: .documentDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        try pixels.write(to: documents.appendingPathComponent("StudioRender.png"), options: .atomic)
        print("Rendered with \\(artwork.modelName), seed \\(artwork.seed), \\(artwork.image.width) by \\(artwork.image.height)")
    }
}

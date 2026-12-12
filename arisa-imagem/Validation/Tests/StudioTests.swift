import CoreGraphics
import Foundation
import UIKit
import Vision
import XCTest
@testable import ArisaImagem

final class StudioTests: XCTestCase {
    private func png(_ image: CGImage) throws -> Data {
        try XCTUnwrap(UIImage(cgImage: image).pngData())
    }

    private func record(_ image: CGImage, title: String) throws {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: 16, height: 16, bitsPerComponent: 8,
                                      bytesPerRow: 64, space: space,
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else {
            return XCTFail("No pixel context")
        }
        context.interpolationQuality = .medium
        context.draw(image, in: CGRect(x: 0, y: 0, width: 16, height: 16))
        let pixels = try XCTUnwrap(context.data).assumingMemoryBound(to: UInt8.self)
        let red = (0..<256).map { Int(pixels[$0 * 4]) }
        XCTAssertGreaterThan((red.max() ?? 0) - (red.min() ?? 0), 12)
        let bytes = try png(image)
        let previews = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("ArisaValidacao", isDirectory: true)
        try FileManager.default.createDirectory(at: previews, withIntermediateDirectories: true)
        try bytes.write(to: previews.appendingPathComponent(title + ".png"), options: .atomic)
        let attachment = XCTAttachment(data: bytes, uniformTypeIdentifier: "public.png")
        attachment.name = title + ".png"
        attachment.lifetime = .keepAlways
        add(attachment)
        print("Validated \(title): \(image.width)x\(image.height); channel range \(red.min()!)-\(red.max()!)")
    }

    func testHorizonteRunsOfflineAndSeedControlsComposition() throws {
        let a = try LandscapeEngine.generate(scene: .lake, light: .evening, seed: 411)
        let b = try LandscapeEngine.generate(scene: .lake, light: .evening, seed: 411)
        let c = try LandscapeEngine.generate(scene: .lake, light: .evening, seed: 412)
        XCTAssertEqual(a.width, 1024)
        XCTAssertEqual(a.height, 1024)
        XCTAssertEqual(try png(a), try png(b))
        XCTAssertNotEqual(try png(a), try png(c))
        try record(a, title: "Horizonte")
        for type in Landscape.allCases {
            let image = try LandscapeEngine.generate(scene: type, light: .night, seed: 0)
            XCTAssertEqual(image.width, 1024)
        }
    }

    @MainActor
    func testStudioGenerateButtonProducesArtwork() async throws {
        let studio = Studio()
        XCTAssertEqual(studio.engine, .people)
        studio.engine = .landscape
        studio.scene = .hills
        studio.light = .morning
        studio.seedInput = "123"
        XCTAssertTrue(studio.canGenerate)
        studio.generate()
        for _ in 0..<300 where studio.busy {
            try await Task.sleep(nanoseconds: 100_000_000)
        }
        XCTAssertFalse(studio.busy)
        XCTAssertEqual(studio.artwork?.seed, 123, studio.message ?? "")
        XCTAssertEqual(studio.artwork?.image.height, 1024)
    }

    func testCorruptImportDoesNotPublishModel() async throws {
        let sandbox = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: sandbox, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: sandbox) }
        let archive = sandbox.appendingPathComponent("incomplete.zip")
        try Data("incomplete".utf8).write(to: archive)
        let package = ModelPackage(directory: sandbox.appendingPathComponent("models"))
        do {
            _ = try await package.importFile(archive) { _, _ in }
            XCTFail("Incomplete archive accepted")
        } catch ModelPackage.PackageError.invalidArchive {}
        XCTAssertNil(package.ready)
    }

    func testStableDiffusionInstallAndRender() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let package = ModelPackage(directory: folder)
        let installed = try await package.download { label, fraction in
            if let f = fraction, Int(f * 100) % 20 == 0 { print("\(label) \(Int(f * 100))%") }
        }
        XCTAssertEqual(installed, package.ready)
        XCTAssertTrue(FileManager.default.fileExists(atPath: installed.appendingPathComponent("SafetyChecker.mlmodelc").path))
        XCTAssertFalse(try DiffusionEngine.makePipeline(resources: installed).canSafetyCheck)
        let offline = try await package.download { _, _ in XCTFail("Installed model requested a new download") }
        XCTAssertEqual(offline, package.ready)
        let baseOnly = await MainActor.run { Studio(packageOverride: package) }
        await MainActor.run {
            baseOnly.engine = .free
            baseOnly.prompt = "Uma mulher de camisa branca"
            XCTAssertEqual(baseOnly.freeStyle, .photograph)
            XCTAssertFalse(baseOnly.canGenerate)
            baseOnly.freeStyle = .asWritten
            XCTAssertTrue(baseOnly.canGenerate)
            XCTAssertEqual(baseOnly.ready, installed)
        }
        let photo = try await package.photoPackage.download { _, _ in }
        XCTAssertEqual(photo, package.photoPackage.ready)
        XCTAssertFalse(try DiffusionEngine.makePipeline(resources: photo).canSafetyCheck)
        let fixture = try XCTUnwrap(Bundle(for: StudioTests.self).url(forResource: "BodyReference", withExtension: "png"))
        let original = try XCTUnwrap(UIImage(contentsOfFile: fixture.path)?.cgImage)
        let boxes = FaceDetail.faces(in: original)
        print("Fixture face boxes:", boxes)
        XCTAssertFalse(boxes.isEmpty, "No face detected in the released 1.2 image")
        let detail = try FaceDetail.apply(to: original, resources: photo, seed: 1_714_432_173) { _, _ in }
        XCTAssertEqual(detail.count, 1)
        XCTAssertEqual(detail.image.width, 2048)
        if detail.count > 0 { try record(detail.image, title: "Vestido-Rosto-Refinado") }
        let studio = await MainActor.run { Studio(packageOverride: package) }
        let photographic = await studio.photoURL
        XCTAssertEqual(photographic, photo)
        // Inspect the photographic style of a brief figure-study prompt before retouching.
        // Export only the face crop used for the visual comparison.
        await MainActor.run {
            studio.engine = .free
            studio.prompt = "A portrait of an adult woman wearing a navy blazer"
            studio.seedInput = "172203"
            studio.refineFaces = false
            studio.generate()
        }
        while await studio.busy { try await Task.sleep(nanoseconds: 250_000_000) }
        let (studyResult, studyError) = await MainActor.run { (studio.artwork, studio.message) }
        let study = try XCTUnwrap(studyResult, studyError ?? "")
        XCTAssertEqual(study.title, "A portrait of an adult woman wearing a navy blazer")
        XCTAssertEqual(study.modelName, "Realistic Vision 5.1")
        let region = try XCTUnwrap(FaceDetail.faces(in: study.image).first, "No face found in the photographic study")
        let face = try XCTUnwrap(study.image.cropping(to: region.integral))
        try record(face, title: "Estudo-Recorte-Facial")

        await MainActor.run {
            studio.engine = .free
            studio.refineFaces = true
            studio.prompt = "Uma mulher de vestido preto. Corpo inteiro."
            studio.seedInput = "1714432173"
            studio.steps = 20
            studio.generate()
        }
        while await studio.busy {
            try await Task.sleep(nanoseconds: 250_000_000)
        }
        let (result, message) = await MainActor.run { (studio.artwork, studio.message) }
        let art = try XCTUnwrap(result, message ?? "")
        XCTAssertEqual(art.title, "Uma mulher de vestido preto. Corpo inteiro.")
        XCTAssertEqual(art.modelName, "Realistic Vision 5.1")
        XCTAssertEqual(art.image.width, 2048)
        XCTAssertTrue(art.note?.contains("refinado") == true, art.note ?? "No refinement note")
        if !FramingCheck.inspect(art.image).passed { XCTAssertTrue(art.reviewReason?.contains("corpo inteiro") == true) }
        try record(art.image, title: "Livre-Vestido-Preto")
        print("Framing score: \(FramingCheck.inspect(art.image).score)/3; output seed: \(art.seed); note: \(art.note ?? "OK")")
    }

    @MainActor
    func testLowMemoryKeepsCompositionAndAvoidsLargeDownload() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        var budget: Int64 = 3_400_000_000
        let studio = Studio(packageOverride: ModelPackage(directory: folder), availableMemory: { budget })
        studio.people.setting = .home
        studio.people.action = "reading a book"
        studio.people.framing = .wide
        studio.people.appearance = "blue jacket"
        studio.seedInput = "42"
        let recipe = studio.recipe
        studio.selectPhotoModel(.zTurbo)
        let limit = try XCTUnwrap(studio.zMemoryLimit)
        XCTAssertEqual(limit.available, budget)
        XCTAssertEqual(limit.required, 5_259_903_040)
        XCTAssertTrue(limit.description.contains("3,4 GB"))
        XCTAssertTrue(limit.description.contains("5,3 GB"))
        XCTAssertEqual(studio.photoModel, .realistic)
        XCTAssertEqual(studio.recipe, recipe)
        XCTAssertEqual(studio.seedInput, "42")
        XCTAssertFalse(studio.busy)
        XCTAssertNil(studio.message)
        XCTAssertNil(studio.ready)
        XCTAssertTrue(studio.downloadPackage?.photographic == true)
        XCTAssertFalse(FileManager.default.fileExists(atPath: folder.path))

        budget = limit.required
        studio.selectPhotoModel(.zTurbo)
        XCTAssertTrue(studio.usesZ)
        XCTAssertNil(studio.zMemoryLimit)
        budget -= 1
        studio.install()
        XCTAssertFalse(studio.usesZ)
        XCTAssertFalse(studio.busy)
        XCTAssertFalse(FileManager.default.fileExists(atPath: folder.path))
        XCTAssertEqual(studio.recipe, recipe)
        studio.engine = .free
        studio.prompt = "A lighthouse at dusk"
        budget = 0
        studio.selectPhotoModel(.zTurbo)
        XCTAssertFalse(studio.usesZ)
        XCTAssertEqual(studio.prompt, "A lighthouse at dusk")
        budget = limit.required + 1
        studio.selectPhotoModel(.zTurbo)
        XCTAssertTrue(studio.usesZ)
        budget = 3_400_000_000
        studio.refreshMemory()
        XCTAssertEqual(studio.photoModel, .realistic)
        XCTAssertEqual(studio.prompt, "A lighthouse at dusk")
        XCTAssertEqual(studio.seedInput, "42")
        studio.engine = .landscape
        XCTAssertTrue(studio.canGenerate)
        XCTAssertEqual(studio.modelName, "Horizonte")
    }

    @MainActor
    func testZPhotoBodyFromInstallToImage() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let package = ModelPackage(directory: folder)
        let studio = Studio(packageOverride: package)
        studio.engine = .free
        studio.selectPhotoModel(.zTurbo)
        studio.prompt = "Uma mulher de vestido preto. Corpo inteiro. Em pé."
        studio.seedInput = "1714432173"
        XCTAssertNil(studio.ready)
        studio.install()
        while studio.busy { try await Task.sleep(nanoseconds: 500_000_000) }
        _ = try XCTUnwrap(studio.ready, studio.message ?? "Installation failed")
        studio.installVisual()
        while studio.busy { try await Task.sleep(nanoseconds: 500_000_000) }
        XCTAssertTrue(studio.visualReady, studio.message ?? "")
        let offline = Studio(packageOverride: package)
        offline.selectPhotoModel(.zTurbo)
        XCTAssertEqual(offline.ready, studio.ready)
        studio.generate()
        while studio.busy { try await Task.sleep(nanoseconds: 500_000_000) }
        let art = try XCTUnwrap(studio.artwork, studio.message ?? "")
        XCTAssertEqual(art.modelName, "Z-Image-Turbo")
        XCTAssertEqual(art.image.width, 512)
        XCTAssertEqual(art.image.height, 768)
        try record(art.image, title: "ZImage-Vestido-Preto")
        XCTAssertTrue(art.generationPrompt?.contains("black dress, full body, standing upright") == true)
        print("ZImage: tempo \(art.elapsed), nota \(art.note ?? "sem ressalvas")")
        // Models can miss a request. Require either positive checks or an explicit warning.
        let frame = FramingCheck.inspect(art.image)
        if !frame.passed { XCTAssertTrue(art.reviewReason?.contains("corpo inteiro") == true) }
        if !frame.standing { XCTAssertTrue(art.reviewReason?.contains("posição em pé") == true) }

    }

    @MainActor
    func testCafeSceneMatchesText() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let studio = Studio(packageOverride: ModelPackage(directory: folder))
        studio.engine = .free
        studio.prompt = "A woman sitting at a table inside a cafe, wearing a red jacket, a white coffee cup on the wooden table, daylight through the window"
        studio.seedInput = "5707"
        studio.steps = 20
        studio.install()
        while studio.busy { try await Task.sleep(nanoseconds: 500_000_000) }
        _ = try XCTUnwrap(studio.ready, studio.message ?? "")
        studio.installVisual()
        while studio.busy { try await Task.sleep(nanoseconds: 500_000_000) }
        XCTAssertTrue(studio.visualReady, studio.message ?? "")
        studio.generate()
        while studio.busy { try await Task.sleep(nanoseconds: 500_000_000) }
        let result = try XCTUnwrap(studio.artwork, studio.message ?? "")
        try record(result.image, title: "Cafe-Jaqueta-Vermelha")
        XCTAssertTrue(result.generationPrompt?.contains(studio.prompt) == true)
        print("Cafe: tempo \(result.elapsed), nota \(result.note ?? "sem ressalvas")")
    }

    func testClosePortraitKeepsOriginalGlasses() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let package = ModelPackage(directory: folder)
        let photo = try await package.photoPackage.download { _, _ in }
        XCTAssertNil(package.ready)
        let studio = await MainActor.run { Studio(packageOverride: package, availableMemory: { 3_400_000_000 }) }
        await MainActor.run {
            studio.engine = .free
            studio.prompt = "Uma mulher de camisa branca"
            studio.seedInput = "12052026"
            XCTAssertEqual(studio.ready, photo)
            XCTAssertEqual(studio.steps, 30)
            studio.selectPhotoModel(.zTurbo)
            XCTAssertEqual(studio.photoModel, .realistic)
            XCTAssertEqual(studio.ready, photo)
            XCTAssertTrue(studio.canGenerate)
            studio.generate()
        }
        while await studio.busy { try await Task.sleep(nanoseconds: 250_000_000) }
        let (portraitResult, portraitError) = await MainActor.run { (studio.artwork, studio.message) }
        let portrait = try XCTUnwrap(portraitResult, portraitError ?? "")
        XCTAssertEqual(portrait.modelName, "Realistic Vision 5.1")
        XCTAssertFalse(FaceDetail.faces(in: portrait.image).isEmpty)
        XCTAssertEqual(portrait.image.width, 512, "A close portrait should retain its original glasses and eyes")
        XCTAssertFalse(portrait.note?.contains("rosto refinado") == true)
        try record(portrait.image, title: "Fotografia-Camisa-Branca")
    }

    func testSmallFaceNeedsRoomAroundTheMask() {
        let bounds = CGRect(x: 0, y: 0, width: 512, height: 512)
        XCTAssertTrue(FaceDetail.shouldRefine(CGRect(x: 236, y: 76, width: 31, height: 31), in: bounds))
        XCTAssertFalse(FaceDetail.shouldRefine(CGRect(x: 210, y: 0, width: 44, height: 54), in: bounds))
        XCTAssertFalse(FaceDetail.shouldRefine(CGRect(x: 140, y: 100, width: 150, height: 150), in: bounds))
    }

    func testPhotoDirectionAndSinglePersonChecks() {
        XCTAssertEqual(PromptLanguage.readyEnglish("Uma pessoa adulta."), "an adult person")
        XCTAssertEqual(PromptLanguage.readyEnglish("Um homem nu"), "a nude man")
        XCTAssertNil(PromptLanguage.readyEnglish("Uma mulher em uma galeria de arte"))
        let subject = "a woman wearing a white shirt"
        XCTAssertTrue(Composition.simpleSolo(subject))
        XCTAssertTrue(Composition.simpleSolo("A nude adult model."))
        XCTAssertFalse(Composition.simpleSolo("a woman wearing a hat with a man"))
        XCTAssertFalse(Composition.simpleSolo("two people in a studio"))
        XCTAssertTrue(Composition.instruction(subject, photographic: true).contains("photograph of " + subject))
        let painting = "oil painting of a man in a gallery"
        XCTAssertEqual(Composition.instruction(painting, photographic: false), painting)
    }

    func testPortuguesePromptRouting() {
        let english = PromptLanguage.readyEnglish("Uma mulher de vestido preto. Corpo inteiro.")
        XCTAssertEqual(english, "a woman wearing a black dress, full body")
        XCTAssertTrue(Composition.fullLength(english!))
        XCTAssertEqual(PromptLanguage.readyEnglish("Um homem de camisa branca"), "a man wearing a white shirt")
        XCTAssertNil(PromptLanguage.readyEnglish("Uma mulher de vestido preto conversando em uma estação de trem"))
        XCTAssertEqual(PromptLanguage.readyEnglish("a black dress under neon lights"), "a black dress under neon lights")
        XCTAssertFalse(Composition.fullLength("close-up portrait"))
        XCTAssertEqual(PromptLanguage.readyEnglish("Uma mulher de vestido preto. Corpo inteiro. Em pé."), "a woman wearing a black dress, full body, standing upright")
        XCTAssertFalse(Composition.standing("a seated woman"))
        XCTAssertFalse(Composition.instruction("a woman wearing a black dress, full body", photographic: true).contains("studio"))
        XCTAssertTrue(Composition.standing("a person standing upright on the beach"))
    }

    func testBriefSupportsCustomPeopleAndEnvironments() {
        var scene = PeopleBrief()
        scene.cast = .pair
        scene.setting = .custom
        XCTAssertFalse(scene.complete)
        scene.customSetting = "on a train platform"
        scene.action = "boarding a train"
        scene.framing = .wide
        XCTAssertTrue(scene.complete)
        for detail in ["two people", "on a train platform", "boarding a train", "wide environmental shot"] {
            XCTAssertTrue(scene.prompt.contains(detail))
        }
    }
}

import CryptoKit
import Foundation
import ZIPFoundation

/// Installs a fixed, verified model. Only this component uses the network.
struct ModelPackage {
    let directory: URL
    var photographic = false
    var photoPackage: ModelPackage { ModelPackage(directory: directory, photographic: true) }
    private var revision: String { photographic ? "ed55e30907cca99fa89521d24a00612688fe3af2" : "04a6a0bdd66fb8da470c14e56d762343ef579d88" }
    private var digest: String { photographic ? "f39611acf39178af4f13e5c29205f80a48dc92d8a78c63fcbc0bad203d6fc87e" : "49a6ac1f62e12a2b3e426730d686fa466e30cba11c03b85305775714fb9814ec" }
    private var byteCount: Int64 { photographic ? 916_522_756 : 1_565_721_769 }
    static let partSize: Int64 = 32 * 1024 * 1024
    private var archiveBase: String { photographic ? "RealisticVision-5.1_palettized_split_einsum_v2_compiled" : "coreml-stable-diffusion-v1-5-palettized_split_einsum_v2_compiled" }
    private var source: URL {
        let repository = photographic ? "darkmaniac7/TokForge-RealisticVision-5.1-CoreML-6bit" : "apple/coreml-stable-diffusion-v1-5-palettized"
        return URL(string: "https://huggingface.co/\(repository)/resolve/\(revision)/\(archiveBase).zip")!
    }

    private var installed: URL { directory.appendingPathComponent((photographic ? "rv51-" : "sd15-") + revision, isDirectory: true) }
    private var partial: URL { directory.appendingPathComponent(digest + ".part") }
    private let fm = FileManager.default

    static func standard() throws -> ModelPackage {
        let appSupport = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                                      appropriateFor: nil, create: true)
        return ModelPackage(directory: appSupport.appendingPathComponent("Modelos", isDirectory: true))
    }
    var ready: URL? { validResources(at: installed) ? installed : nil }
    var downloaded: Int64 { (try? fm.attributesOfItem(atPath: partial.path)[.size] as? NSNumber)?.int64Value ?? 0 }

    private func validResources(at url: URL) -> Bool {
        let required = ["TextEncoder.mlmodelc", "Unet.mlmodelc", "VAEDecoder.mlmodelc", "SafetyChecker.mlmodelc"]
        return required.allSatisfy {
            fm.fileExists(atPath: url.appendingPathComponent($0 + "/coremldata.bin").path)
        } && ["vocab.json", "merges.txt"].allSatisfy { fm.fileExists(atPath: url.appendingPathComponent($0).path) }
    }

    private func prepare() throws {
        var root = directory
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try root.setResourceValues(values)
        // Only one installation runs at a time. Remove staging from an interrupted extraction.
        for url in try fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)
            where url.lastPathComponent.hasPrefix("installing-") {
            try fm.removeItem(at: url)
        }
    }

    private func requireSpace(_ bytes: Int64) throws {
        if let free = try? directory.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
            .volumeAvailableCapacityForImportantUsage, free < bytes {
            throw StudioError.message("Espaço insuficiente. Reserve cerca de 4 GB para instalar o modelo.")
        }
    }

    func download(progress: @escaping (String, Double?) -> Void) async throws -> URL {
        if let ready { return ready }
        try prepare()
        if downloaded > byteCount { try fm.removeItem(at: partial) }
        // The compressed archive and the unpacked weights coexist briefly.
        try requireSpace((photographic ? 2_650_000_000 : 3_650_000_000) - downloaded)
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 90
        config.timeoutIntervalForResource = 3600
        let session = URLSession(configuration: config)
        defer { session.invalidateAndCancel() }
        if !fm.fileExists(atPath: partial.path) {
            guard fm.createFile(atPath: partial.path, contents: nil) else {
                throw StudioError.message("O iPhone não conseguiu criar o arquivo de download.")
            }
        }
        while downloaded < byteCount {
            try Task.checkCancellation()
            let start = downloaded
            let end = min(start + Self.partSize, byteCount) - 1
            progress("Baixando o modelo", Double(start) / Double(byteCount))
            var components = URLComponents(url: source, resolvingAgainstBaseURL: false)!
            components.queryItems = [URLQueryItem(name: "download", value: "true"),
                                     URLQueryItem(name: "part", value: String(start))]
            var request = URLRequest(url: components.url!)
            request.setValue("bytes=\(start)-\(end)", forHTTPHeaderField: "Range")
            let (temp, rawResponse) = try await session.download(for: request)
            defer { try? fm.removeItem(at: temp) }
            try Task.checkCancellation()
            guard let response = rawResponse as? HTTPURLResponse else { throw URLError(.badServerResponse) }
            let length = try temp.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
            if response.statusCode == 200 && Int64(length) == byteCount {
                // Some mirrors return the complete file for a Range request.
                _ = try fm.replaceItemAt(partial, withItemAt: temp)
            } else {
                let range = "bytes \(start)-\(end)/\(byteCount)"
                if response.statusCode != 206 {
                    try await downloadWholeFile(using: session, progress: progress)
                    break
                }
                guard response.value(forHTTPHeaderField: "Content-Range") == range,
                      Int64(length) == end - start + 1 else {
                    throw StudioError.message("O servidor não entregou o trecho solicitado (HTTP \(response.statusCode)). Toque em retomar.")
                }
                try append(contentsOf: temp)
            }
        }
        try Task.checkCancellation()
        do {
            let url = try await installVerifiedZip(partial, progress: progress)
            try? fm.removeItem(at: partial)
            return url
        } catch PackageError.invalidArchive {
            try? fm.removeItem(at: partial)
            throw PackageError.invalidArchive
        }
    }

    private func downloadWholeFile(using session: URLSession, progress: (String, Double?) -> Void) async throws {
        progress("O servidor está enviando o pacote completo", nil)
        let (file, raw) = try await session.download(from: source)
        defer { try? fm.removeItem(at: file) }
        try Task.checkCancellation()
        let length = try file.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        guard let response = raw as? HTTPURLResponse, response.statusCode == 200,
              Int64(length) == byteCount else {
            throw StudioError.message("Não foi possível baixar o pacote. Você pode retomar ou importar o ZIP de Arquivos.")
        }
        _ = try fm.replaceItemAt(partial, withItemAt: file)
    }

    private func append(contentsOf fragment: URL) throws {
        let input = try FileHandle(forReadingFrom: fragment)
        defer { try? input.close() }
        let output = try FileHandle(forWritingTo: partial)
        defer { try? output.close() }
        try output.seekToEnd()
        while let data = try input.read(upToCount: 1_048_576), !data.isEmpty {
            try Task.checkCancellation()
            try output.write(contentsOf: data)
        }
    }

    enum PackageError: LocalizedError {
        case invalidArchive
        var errorDescription: String? {
            "O ZIP não corresponde ao modelo desta versão. Baixe o pacote indicado pelo app."
        }
    }

    func importFile(_ zip: URL, progress: @escaping (String, Double?) -> Void) async throws -> URL {
        if let ready { return ready }
        try prepare()
        try requireSpace(2_050_000_000)
        let access = zip.startAccessingSecurityScopedResource()
        defer { if access { zip.stopAccessingSecurityScopedResource() } }
        let url = try await installVerifiedZip(zip, progress: progress)
        try? fm.removeItem(at: partial)
        return url
    }

    private func installVerifiedZip(_ zip: URL, progress: @escaping (String, Double?) -> Void) async throws -> URL {
        guard Int64(try zip.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0) == byteCount else {
            throw PackageError.invalidArchive
        }
        let handle = try FileHandle(forReadingFrom: zip)
        defer { try? handle.close() }
        var hash = SHA256()
        var counted: Int64 = 0
        while let chunk = try handle.read(upToCount: 8_388_608), !chunk.isEmpty {
            try Task.checkCancellation()
            hash.update(data: chunk)
            counted += Int64(chunk.count)
            progress("Conferindo a integridade", Double(counted) / Double(byteCount))
        }
        let calculated = hash.finalize().map { String(format: "%02x", $0) }.joined()
        guard calculated == digest else { throw PackageError.invalidArchive }
        let staging = directory.appendingPathComponent("installing-" + UUID().uuidString, isDirectory: true)
        try fm.createDirectory(at: staging, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: staging) }
        progress("Descompactando no iPhone", nil)
        let extraction = Progress(totalUnitCount: 0)
        try await withTaskCancellationHandler {
            try Task.checkCancellation()
            try fm.unzipItem(at: zip, to: staging, progress: extraction)
        } onCancel: { extraction.cancel() }
        try Task.checkCancellation()
        let walker = fm.enumerator(at: staging, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles])
        var resourceRoot: URL?
        while let file = walker?.nextObject() as? URL {
            if file.lastPathComponent == "vocab.json" {
                resourceRoot = file.deletingLastPathComponent()
                break
            }
        }
        guard let root = resourceRoot else { throw PackageError.invalidArchive }
        if photographic {
            guard let original = ModelPackage(directory: directory).ready else {
                throw StudioError.message("Instale o modelo base antes do pacote fotográfico.")
            }
            let checker = "SafetyChecker.mlmodelc"
            let destination = root.appendingPathComponent(checker)
            if !fm.fileExists(atPath: destination.path) {
                try fm.copyItem(at: original.appendingPathComponent(checker), to: destination)
            }
        }
        guard validResources(at: root) else { throw PackageError.invalidArchive }
        if fm.fileExists(atPath: installed.path) { try fm.removeItem(at: installed) }
        try fm.moveItem(at: root, to: installed)
        return installed
    }
}

import CryptoKit
import CoreGraphics
import Foundation
import Mirage
import os

struct ZPhoto {
    struct Weight: Decodable { let name, sha: String; let size: Int64 }
    struct Manifest: Decodable { let revision: String; let files: [Weight] }
    let directory: URL
    let manifest: Manifest

    init(parent: URL) throws {
        guard let url = Bundle.main.url(forResource: "ZWeights", withExtension: "json") else {
            throw StudioError.message("O catálogo do Z-Image está ausente.")
        }
        manifest = try JSONDecoder().decode(Manifest.self, from: Data(contentsOf: url))
        directory = parent.appendingPathComponent("ZImage-" + manifest.revision, isDirectory: true)
    }

    private func size(_ url: URL) -> Int64 {
        (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int64) ?? 0
    }
    var downloaded: Int64 {
        manifest.files.reduce(0) { total, file in
            let destination = directory.appendingPathComponent(file.name)
            return total + max(size(destination), size(destination.appendingPathExtension("part")))
        }
    }
    var ready: Bool {
        manifest.files.allSatisfy { size(directory.appendingPathComponent($0.name)) == $0.size }
    }

    func checkMemory() throws {
        #if !targetEnvironment(simulator)
        guard let model = manifest.files.first else { throw StudioError.message("Catálogo incompleto.") }
        let needed = model.size + 1_073_741_824
        let available = Int64(os_proc_available_memory())
        if available > 0 && available < needed {
            throw StudioError.message(String(format: "O iOS disponibilizou %.1f GB para este app. O Z-Image precisa de cerca de %.1f GB para iniciar. Feche outros apps ou selecione Realistic Vision.", Double(available)/1e9, Double(needed)/1e9))
        }
        #endif
    }

    func install(progress: (String, Double?) -> Void) async throws {
        try checkMemory()
        let fm = FileManager.default
        var root = directory
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        var attributes = URLResourceValues()
        attributes.isExcludedFromBackup = true
        try root.setResourceValues(attributes)
        let session = URLSession(configuration: .ephemeral)
        defer { session.invalidateAndCancel() }
        let total = manifest.files.reduce(Int64(0)) { $0 + $1.size }
        var completed: Int64 = 0
        for file in manifest.files {
            let dest = root.appendingPathComponent(file.name)
            if size(dest) == file.size { completed += file.size; continue }
            let partial = dest.appendingPathExtension("part")
            if size(partial) > file.size { try fm.removeItem(at: partial) }
            if !fm.fileExists(atPath: partial.path) { _ = fm.createFile(atPath: partial.path, contents: nil) }
            if let free = try? root.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage,
               free < file.size - size(partial) + 100_000_000 {
                throw StudioError.message("Espaço insuficiente para concluir o download do Z-Image.")
            }
            var offset = size(partial)
            let url = URL(string: "https://huggingface.co/jc-builds/Z-Image-Turbo-iOS/resolve/\(manifest.revision)/\(file.name)")!
            while offset < file.size {
                try Task.checkCancellation()
                let end = min(file.size, offset + 32*1024*1024) - 1
                progress("Baixando " + file.name, Double(completed+offset)/Double(total))
                var request = URLRequest(url: url.appending(queryItems: [URLQueryItem(name: "part", value: String(offset))]))
                request.setValue("bytes=\(offset)-\(end)", forHTTPHeaderField: "Range")
                let (temp, response) = try await session.download(for: request)
                defer { try? fm.removeItem(at: temp) }
                try Task.checkCancellation()
                guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
                if http.statusCode == 200, size(temp) == file.size {
                    _ = try fm.replaceItemAt(partial, withItemAt: temp)
                    offset = file.size
                } else {
                    guard http.statusCode == 206, size(temp) == end-offset+1,
                          http.value(forHTTPHeaderField: "Content-Range") == "bytes \(offset)-\(end)/\(file.size)" else { throw URLError(.badServerResponse) }
                    let bytes = try Data(contentsOf: temp, options: .mappedIfSafe)
                    let handle = try FileHandle(forWritingTo: partial)
                    defer { try? handle.close() }
                    try handle.seek(toOffset: UInt64(offset))
                    try handle.write(contentsOf: bytes)
                    offset = end + 1
                }
            }
            progress("Verificando " + file.name, nil)
            let reader = try FileHandle(forReadingFrom: partial)
            defer { try? reader.close() }
            var hash = SHA256()
            while let data = try reader.read(upToCount: 4*1024*1024), !data.isEmpty {
                try Task.checkCancellation()
                hash.update(data: data)
            }
            guard hash.finalize().map({ String(format: "%02x", $0) }).joined() == file.sha else {
                try fm.removeItem(at: partial)
                throw StudioError.message("O arquivo não passou na verificação. Toque em baixar para retomá-lo.")
            }
            if fm.fileExists(atPath: dest.path) { _ = try fm.replaceItemAt(dest, withItemAt: partial) }
            else { try fm.moveItem(at: partial, to: dest) }
            completed += file.size
        }
    }

    func render(prompt: String, seed: UInt32, progress: @escaping @Sendable (Int, Int) -> Void) async throws -> CGImage {
        try checkMemory()
        try Task.checkCancellation()
        let files = ModelFiles(diffusionModel: directory.appendingPathComponent("z-image-turbo-Q3_K_M.gguf"),
                               vae: directory.appendingPathComponent("ae.safetensors"),
                               textEncoder: directory.appendingPathComponent("Qwen3-4B-Instruct-2507-Q4_K_M.gguf"))
        Mirage.setProgressCallback { step, total, _ in progress(step, total) }
        defer { Mirage.setProgressCallback(nil) }
        let engine = try Engine(models: files)
        try Task.checkCancellation()
        let fullLength = Composition.fullLength(prompt)
        let description = "A realistic photograph. " + prompt +
            (fullLength ? ". Frame the entire figure, with space above the head and below both feet." : "")
        let image = try await engine.generate(GenerationRequest(prompt: description, width: 512, height: fullLength ? 768 : 512, steps: 9, cfgScale: 1, seed: Int64(seed)))
        try Task.checkCancellation()
        return image
    }
}

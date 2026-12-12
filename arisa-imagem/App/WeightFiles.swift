import CryptoKit
import Foundation

struct WeightFiles {
    struct Weight: Decodable { let name, sha: String; let size: Int64 }
    struct Manifest: Decodable { let revision: String; let files: [Weight] }
    let directory: URL
    let manifest: Manifest

    let repository: String
    init(parent: URL, resource: String, repository: String, prefix: String) throws {
        self.repository = repository
        guard let url = Bundle.main.url(forResource: resource, withExtension: "json") else {
            throw StudioError.message("O catálogo de arquivos está ausente.")
        }
        manifest = try JSONDecoder().decode(Manifest.self, from: Data(contentsOf: url))
        directory = parent.appendingPathComponent(prefix + "-" + manifest.revision, isDirectory: true)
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

    func install(progress: (String, Double?) -> Void) async throws {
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
            try fm.createDirectory(at: dest.deletingLastPathComponent(), withIntermediateDirectories: true)
            if size(dest) == file.size { completed += file.size; continue }
            let partial = dest.appendingPathExtension("part")
            if size(partial) > file.size { try fm.removeItem(at: partial) }
            if !fm.fileExists(atPath: partial.path) { _ = fm.createFile(atPath: partial.path, contents: nil) }
            if let free = try? root.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage,
               free < file.size - size(partial) + 100_000_000 {
                throw StudioError.message("Espaço insuficiente para concluir o download dos arquivos.")
            }
            var offset = size(partial)
            let url = URL(string: "https://huggingface.co/\(repository)/resolve/\(manifest.revision)/\(file.name)")!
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

}

import Foundation

extension Site {
    static func download(_ package: PackageInfo, to folder: URL, progress: (@Sendable (Int) -> Void)? = nil) async throws -> URL {
        let manager = FileManager.default
        try manager.createDirectory(at: folder, withIntermediateDirectories: true)
        let (results, continuation) = AsyncThrowingStream<URL, Error>.makeStream()
        let delegate = Site(progress: progress, result: continuation) { temp, response in
            guard allowed(response.url) else { throw Failure.origin }
            guard (response as? HTTPURLResponse)?.statusCode == 200,
                  response.url?.lastPathComponent == package.filename else { throw Failure.package }
            try validate(temp, length: response.expectedContentLength)
            try quarantine(temp)
            return try store(temp, named: package.filename, in: folder)
        }
        let transfer = URLSession(configuration: .ephemeral, delegate: delegate, delegateQueue: nil)
        defer { transfer.invalidateAndCancel() }
        try Task.checkCancellation()
        transfer.downloadTask(with: package.url).resume()
        var iterator = results.makeAsyncIterator()
        guard let output = try await iterator.next() else { throw CancellationError() }
        return output
    }

    static func quarantine(_ temp: URL) throws {
        // Preserve the usual macOS Internet download check even outside an app bundle.
        let quarantine = "0083;" + String(Int(Date().timeIntervalSince1970), radix: 16) + ";FullBucket;" + UUID().uuidString
        let status = quarantine.withCString { bytes in
            setxattr(temp.path, "com.apple.quarantine", bytes, strlen(bytes), 0, 0)
        }
        guard status == 0 else { throw POSIXError(.EIO) }
    }

    static func validate(_ url: URL, length: Int64) throws {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        let size = try handle.seekToEnd()
        try handle.seek(toOffset: 0)
        guard size > 28, length < 0 || size == length,
              try handle.read(upToCount: 4) == Data("xar!".utf8) else { throw Failure.package }
    }

    static func store(_ temp: URL, named filename: String, in folder: URL) throws -> URL {
        let original = folder.appending(path: filename)
        var destination = original
        var number = 2
        while FileManager.default.fileExists(atPath: destination.path) {
            destination = original.deletingPathExtension()
            destination = folder.appending(path: destination.lastPathComponent + " (\(number)).pkg")
            number += 1
        }
        try FileManager.default.moveItem(at: temp, to: destination)
        return destination
    }
}

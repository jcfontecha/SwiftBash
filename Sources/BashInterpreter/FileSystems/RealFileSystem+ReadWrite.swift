import Foundation

extension RealFileSystem {

    // MARK: Reading

    public func readData(_ path: String) async throws -> Data {
        let url = URL(fileURLWithPath: path)
        do {
            return try Data(contentsOf: url)
        } catch let error as NSError where error.code == NSFileReadNoSuchFileError {
            throw FileSystemError.notFound(path)
        } catch let error as NSError where error.code == NSFileReadInapplicableStringEncodingError {
            throw FileSystemError.isADirectory(path)
        } catch let error as NSError where error.code == NSFileReadNoPermissionError {
            throw FileSystemError.permissionDenied(path)
        }
    }

    public func openRead(_ path: String) async throws -> InputSource {
        // True streaming: feed 64 KB chunks into an AsyncStream from a
        // background read on a FileHandle.
        let handle: FileHandle
        do {
            handle = try FileHandle(forReadingFrom: URL(fileURLWithPath: path))
        } catch let error as NSError where error.code == NSFileReadNoSuchFileError
                                    || error.code == NSFileNoSuchFileError {
            throw FileSystemError.notFound(path)
        } catch let error as NSError where error.code == NSFileReadNoPermissionError {
            throw FileSystemError.permissionDenied(path)
        }

        let stream = AsyncStream<Data> { continuation in
            Task.detached {
                let chunkSize = 64 * 1024
                while !Task.isCancelled {
                    let chunk = handle.readData(ofLength: chunkSize)
                    if chunk.isEmpty { break }
                    continuation.yield(chunk)
                }
                try? handle.close()
                continuation.finish()
            }
        }
        return InputSource(bytes: stream)
    }

    // MARK: Writing

    public func writeData(_ data: Data, to path: String, append: Bool) async throws {
        let url = URL(fileURLWithPath: path)
        if !append {
            do {
                try data.write(to: url)
                return
            } catch {
                throw writeFailure(error, path)
            }
        }
        // Append mode.
        if !fileManager.fileExists(atPath: path) {
            _ = fileManager.createFile(atPath: path, contents: nil)
        }
        let handle: FileHandle
        do {
            handle = try FileHandle(forWritingTo: url)
        } catch {
            throw writeFailure(error, path)
        }
        defer { try? handle.close() }
        try handle.seekToEnd()
        try handle.write(contentsOf: data)
    }

    public func openWrite(_ path: String, append: Bool) async throws -> OutputSink {
        // Prime the file (creates parent? no — caller's job) and open
        // a FileHandle for streaming writes.
        let url = URL(fileURLWithPath: path)
        if append {
            if !fileManager.fileExists(atPath: path) {
                if !fileManager.createFile(atPath: path, contents: nil) {
                    throw writeFailure(nil, path)
                }
            }
        } else {
            // Truncate by writing zero bytes.
            do {
                try Data().write(to: url)
            } catch {
                throw writeFailure(error, path)
            }
        }

        let handle: FileHandle
        do {
            handle = try FileHandle(forWritingTo: url)
        } catch {
            throw writeFailure(error, path)
        }
        if append { _ = try? handle.seekToEnd() }

        let handleBox = FileHandleBox(handle: handle)
        return OutputSink(
            bufferingPolicy: .bufferingOldest(0),
            onWrite: { [handleBox] data in handleBox.write(data) },
            onFinish: { [handleBox] in handleBox.close() })
    }

    public func makeTempPath(prefix: String) async throws -> String {
        let dir = NSTemporaryDirectory() + "swift-bash"
        try? await createDirectory(dir, intermediates: true)
        return "\(dir)/\(prefix)-\(UUID().uuidString)"
    }

    public func touch(_ path: String) async throws {
        if !fileManager.fileExists(atPath: path) {
            if !fileManager.createFile(atPath: path, contents: Data()) {
                throw writeFailure(nil, path)
            }
            return
        }
        // Update mtime to now.
        try fileManager.setAttributes([.modificationDate: Date()], ofItemAtPath: path)
    }

    /// Why `path` couldn't be written, in the shell's terms.
    private func writeFailure(_ error: Error?, _ path: String) -> FileSystemError {
        var isDirectory: ObjCBool = false
        let folder = (path as NSString).deletingLastPathComponent
        if fileManager.fileExists(atPath: path, isDirectory: &isDirectory), isDirectory.boolValue {
            return .isADirectory(path)
        }
        guard fileManager.fileExists(atPath: folder, isDirectory: &isDirectory) else { return .notFound(path) }
        guard isDirectory.boolValue else { return .notADirectory(path) }
        guard fileManager.isWritableFile(atPath: fileManager.fileExists(atPath: path) ? path : folder) else {
            return .permissionDenied(path)
        }
        return .io(error?.localizedDescription ?? "could not create the file")
    }
}

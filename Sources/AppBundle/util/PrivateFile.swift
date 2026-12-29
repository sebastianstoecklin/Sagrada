import Darwin
import Foundation

/// Files containing user settings, state or task output are private from the
/// first byte. Publish completed writes atomically on the same filesystem.
enum PrivateFile {
    static func create(at url: URL) throws -> FileHandle {
        let flags = O_CREAT | O_EXCL | O_NOFOLLOW | O_WRONLY | O_CLOEXEC
        let fd = unsafe open(url.path, flags, mode_t(0o600))
        guard fd >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        return FileHandle(fileDescriptor: fd, closeOnDealloc: true)
    }

    static func write(_ data: Data, to url: URL, replace: Bool = true) throws {
        let temp = url.deletingLastPathComponent().appendingPathComponent(".sagrada-\(UUID().uuidString).tmp")
        let handle = try create(at: temp)
        do {
            try handle.write(contentsOf: data)
            try handle.close()
            let flags = replace ? UInt32(0) : UInt32(RENAME_EXCL)
            guard unsafe renamex_np(temp.path, url.path, flags) == 0 else {
                throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
            }
        } catch {
            try? handle.close()
            _ = unsafe unlink(temp.path)
            throw error
        }
    }
}

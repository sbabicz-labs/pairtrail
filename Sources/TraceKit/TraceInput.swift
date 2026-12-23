import Foundation
#if canImport(Darwin)
import Darwin
#else
import Glibc
#endif

package struct TraceInput {
    private let file: FileHandle
    private let followedURL: URL?

    package init(_ file: FileHandle) {
        self.file = file
        followedURL = nil
    }

    package init(_ url: URL, follow: Bool) throws {
        guard url.isFileURL, url.host == nil || url.host == "" || url.host == "localhost",
              !url.path.utf8.contains(0) else { throw TraceError.notRegular }
        // A swapped FIFO must not block the reader before we can inspect the descriptor.
        let fd = open(url.path, O_RDONLY | O_CLOEXEC | O_NONBLOCK | O_NOFOLLOW | O_NOCTTY)
        guard fd >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG else {
            close(fd)
            throw TraceError.notRegular
        }
        file = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        followedURL = follow ? url : nil
    }

    // FileHandle.read(upToCount:) can wait for a full buffer on a live pipe.
    package func next() throws -> Data? {
        let fd = file.fileDescriptor
        if let url = followedURL {
            var now = stat()
            var original = stat()
            let offset = try file.offset()
            guard fstat(fd, &original) == 0, lstat(url.path, &now) == 0,
                  now.st_dev == original.st_dev, now.st_ino == original.st_ino, now.st_size >= offset else {
                throw TraceError.replaced
            }
        }
        var descriptor = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
        let ready = poll(&descriptor, 1, 150)
        if ready == 0 || (ready < 0 && errno == EINTR) { return Data() }
        guard ready > 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        var data = Data(count: 65536)
        let count = data.withUnsafeMutableBytes { read(fd, $0.baseAddress, $0.count) }
        if count < 0 && (errno == EINTR || errno == EAGAIN) { return Data() }
        guard count >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        if count == 0 && followedURL == nil { return nil }
        return data.prefix(count)
    }
}

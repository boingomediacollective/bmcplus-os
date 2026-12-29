import CDeviceOpen
import CryptoKit
import Foundation

public struct WriteProgress: Equatable, Sendable {
    public enum Phase: Int, CaseIterable, Sendable { case checking, writing, verifying }
    public var phase: Phase
    public var done: UInt64
    public var total: UInt64
    public var fraction: Double { total == 0 ? 0 : Double(done) / Double(total) }

    public init(phase: Phase, done: UInt64, total: UInt64) {
        self.phase = phase
        self.done = done
        self.total = total
    }
}

/// Copies an image onto an open disk and proves the copy is exact.
///
/// It only ever touches the descriptor it is given. Choosing the disk and
/// getting permission happen elsewhere.
public struct StickWriter {
    static let chunk = 4 * 1024 * 1024
    static let sector: UInt64 = 512

    let image: OSImage
    let progress: (WriteProgress) -> Void
    let isCancelled: () -> Bool

    public init(image: OSImage, progress: @escaping (WriteProgress) -> Void, isCancelled: @escaping () -> Bool) {
        self.image = image
        self.progress = progress
        self.isCancelled = isCancelled
    }

    /// Reads the whole image and returns its SHA-256. Runs before anything is
    /// erased, so a damaged download never costs the person their stick.
    public func checkImage() throws -> String {
        let hash = try hashImage(phase: .checking)
        if let expected = image.sha256, expected != hash { throw MakerError.imageDamaged }
        return hash
    }

    /// Writes the image, then reads the disk back and compares it with `hash`.
    public func write(to fd: Int32, deviceSize: UInt64, hash: String) throws {
        guard image.size > 0, padded(image.size) <= deviceSize else { throw MakerError.stickTooSmall }
        guard let source = try? FileHandle(forReadingFrom: image.url) else { throw MakerError.imageUnreadable }
        defer { try? source.close() }

        let buffer = Self.makeBuffer()
        defer { buffer.deallocate() }

        // The start of the disk is cleared now and filled in last. If the copy
        // is interrupted, the stick is blank instead of half working.
        memset(buffer.baseAddress!, 0, buffer.count)
        try put(buffer, count: Int(min(UInt64(Self.chunk), padded(image.size))), at: 0, on: fd)
        // An old partition table can also leave a copy at the very end.
        let tail = min(UInt64(1024 * 1024), deviceSize - padded(image.size)) / Self.sector * Self.sector
        if tail > 0 { try put(buffer, count: Int(tail), at: deviceSize - tail, on: fd) }

        let headLength = min(UInt64(Self.chunk), image.size)
        var offset = headLength
        while offset < image.size {
            if isCancelled() { throw MakerError.cancelled }
            let length = try copyChunk(from: source, at: offset, using: buffer, to: fd)
            offset += length
            progress(WriteProgress(phase: .writing, done: offset - headLength, total: image.size))
        }
        if isCancelled() { throw MakerError.cancelled }
        try flush(fd)
        _ = try copyChunk(from: source, at: 0, using: buffer, to: fd)
        try flush(fd)
        progress(WriteProgress(phase: .writing, done: image.size, total: image.size))

        guard try hashDevice(fd, using: buffer) == hash else { throw MakerError.copyMismatch }
    }

    // MARK: - Pieces

    private func copyChunk(from source: FileHandle, at offset: UInt64, using buffer: UnsafeMutableRawBufferPointer,
                           to fd: Int32) throws -> UInt64 {
        let wanted = Int(min(UInt64(Self.chunk), image.size - offset))
        var filled = 0
        while filled < wanted {
            let got = pread(source.fileDescriptor, buffer.baseAddress! + filled, wanted - filled, off_t(offset) + off_t(filled))
            if got < 0 && errno == EINTR { continue }
            guard got > 0 else { throw MakerError.imageUnreadable }
            filled += got
        }
        let whole = Int(padded(UInt64(wanted)))
        if whole > wanted { memset(buffer.baseAddress! + wanted, 0, whole - wanted) }
        try put(buffer, count: whole, at: offset, on: fd)
        return UInt64(wanted)
    }

    private func put(_ buffer: UnsafeMutableRawBufferPointer, count: Int, at offset: UInt64, on fd: Int32) throws {
        var written = 0
        while written < count {
            let got = pwrite(fd, buffer.baseAddress! + written, count - written, off_t(offset) + off_t(written))
            if got < 0 && errno == EINTR { continue }
            guard got > 0 else { throw MakerError.writeFailed(Self.reason()) }
            written += got
        }
    }

    private func flush(_ fd: Int32) throws {
        // Disks answer to the ioctl, plain files (used in tests) to fsync.
        guard bmc_device_flush(fd) == 0 || fsync(fd) == 0 else { throw MakerError.writeFailed(Self.reason()) }
    }

    private func hashDevice(_ fd: Int32, using buffer: UnsafeMutableRawBufferPointer) throws -> String {
        _ = fcntl(fd, F_NOCACHE, 1)
        var hash = SHA256()
        var offset: UInt64 = 0
        while offset < image.size {
            if isCancelled() { throw MakerError.cancelled }
            let wanted = Int(min(UInt64(Self.chunk), image.size - offset))
            let whole = Int(padded(UInt64(wanted)))
            var filled = 0
            while filled < whole {
                let got = pread(fd, buffer.baseAddress! + filled, whole - filled, off_t(offset) + off_t(filled))
                if got < 0 && errno == EINTR { continue }
                guard got > 0 else { throw MakerError.readBackFailed(Self.reason()) }
                filled += got
            }
            hash.update(bufferPointer: UnsafeRawBufferPointer(rebasing: buffer[0..<wanted]))
            offset += UInt64(wanted)
            progress(WriteProgress(phase: .verifying, done: offset, total: image.size))
        }
        return hash.finalize().hex
    }

    private func hashImage(phase: WriteProgress.Phase) throws -> String {
        guard let source = try? FileHandle(forReadingFrom: image.url) else { throw MakerError.imageUnreadable }
        defer { try? source.close() }
        var hash = SHA256()
        var done: UInt64 = 0
        while done < image.size {
            if isCancelled() { throw MakerError.cancelled }
            let count: Int = try autoreleasepool {
                guard let data = try? source.read(upToCount: Self.chunk), !data.isEmpty else { throw MakerError.imageUnreadable }
                hash.update(data: data)
                return data.count
            }
            done += UInt64(count)
            progress(WriteProgress(phase: phase, done: min(done, image.size), total: image.size))
        }
        guard done == image.size else { throw MakerError.imageDamaged }
        return hash.finalize().hex
    }

    private func padded(_ length: UInt64) -> UInt64 { (length + Self.sector - 1) / Self.sector * Self.sector }

    /// Raw disks need page aligned memory.
    private static func makeBuffer() -> UnsafeMutableRawBufferPointer {
        .allocate(byteCount: chunk, alignment: Int(getpagesize()))
    }

    private static func reason() -> String { String(cString: strerror(errno)) }
}

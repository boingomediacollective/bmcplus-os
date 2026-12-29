import CDeviceOpen
import Foundation

/// The whole job, in the order that keeps other disks safe.
@MainActor
public final class StickMaker {
    private let watcher: DiskWatcher
    private let mayWrite: (Disk, UInt64) -> Bool

    public convenience init(watcher: DiskWatcher) {
        self.init(watcher: watcher) { DiskPolicy.verdict(for: $0, imageSize: $1) == .usable }
    }

    /// `mayWrite` exists so the self-test can use a disk image as its "stick".
    /// The app always goes through the public initializer above.
    package init(watcher: DiskWatcher, mayWrite: @escaping (Disk, UInt64) -> Bool) {
        self.watcher = watcher
        self.mayWrite = mayWrite
    }

    /// Returns true when the stick was also ejected.
    public func make(_ chosen: Disk, from image: OSImage, cancel: CancelFlag,
                     progress: @escaping @Sendable (WriteProgress) -> Void) async throws -> Bool {
        let writer = StickWriter(image: image, progress: progress, isCancelled: { cancel.isSet })

        // 1. The image must be good before anything is erased.
        let hash: String
        do {
            hash = try await Self.background { try writer.checkImage() }
        } catch MakerError.cancelled {
            throw MakerError.cancelledEarly
        }

        // 2. The stick must still be the one that was confirmed.
        try confirm(chosen, imageSize: image.size)
        try await watcher.hold(chosen.bsdName)

        let fd: Int32
        do {
            // 3. macOS asks for the password, for this one device.
            let path = chosen.rawDevicePath
            let prompt = "BMC+ USB Maker will erase \(chosen.name) (\(ByteText.size(chosen.size))) and write BMC+ OS to it."
            fd = try await Self.background {
                switch bmc_open_device(path, prompt) {
                case let fd where fd >= 0: return fd
                case Int32(BMC_OPEN_CANCELLED): throw MakerError.passwordCancelled
                default: throw MakerError.accessRefused
                }
            }
        } catch {
            watcher.releaseHeld()
            throw error
        }

        do {
            defer { close(fd) }
            // 4. The password prompt can sit there for minutes, so check again.
            try confirm(chosen, imageSize: image.size)
            var blocks: UInt64 = 0
            var blockSize: UInt32 = 0
            guard bmc_device_geometry(fd, &blocks, &blockSize) == 0,
                  blocks * UInt64(blockSize) == chosen.size else { throw MakerError.stickChanged }

            // 5. Write and read back.
            try await Self.background { try writer.write(to: fd, deviceSize: chosen.size, hash: hash) }
        } catch {
            watcher.releaseHeld()
            throw error
        }
        return await watcher.ejectHeld()
    }

    private func confirm(_ chosen: Disk, imageSize: UInt64) throws {
        guard let now = watcher.describe(chosen.bsdName), now.isSameDisk(as: chosen), mayWrite(now, imageSize) else {
            throw MakerError.stickChanged
        }
    }

    private static func background<T: Sendable>(_ work: @escaping () throws -> T) async throws -> T {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async { continuation.resume(with: Result(catching: work)) }
        }
    }
}

public final class CancelFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var value = false
    public init() {}
    public var isSet: Bool { lock.withLock { value } }
    public func set() { lock.withLock { value = true } }
}

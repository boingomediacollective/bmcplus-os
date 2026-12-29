import DiskArbitration
import Foundation
import IOKit

/// Keeps a live list of the disks plugged into the Mac, and handles unmounting
/// and ejecting. Everything here runs on the main queue.
@MainActor
public final class DiskWatcher {
    private let session: DASession
    private var disks: [String: DADisk] = [:]
    /// While a stick is being written, macOS must not mount what appears on it.
    private var heldName: String?
    public var onChange: (() -> Void)?

    public init?() {
        guard let session = DASessionCreate(kCFAllocatorDefault) else { return nil }
        self.session = session
        DASessionSetDispatchQueue(session, .main)
        let context = Unmanaged.passUnretained(self).toOpaque()
        DARegisterDiskAppearedCallback(session, nil, { disk, context in
            DiskWatcher.from(context) { $0.appeared(disk) }
        }, context)
        DARegisterDiskDisappearedCallback(session, nil, { disk, context in
            DiskWatcher.from(context) { $0.disappeared(disk) }
        }, context)
        DARegisterDiskDescriptionChangedCallback(session, nil, nil, { disk, _, context in
            DiskWatcher.from(context) { $0.appeared(disk) }
        }, context)
        DARegisterDiskMountApprovalCallback(session, nil, { disk, context in
            guard let context, let name = DADiskGetBSDName(disk).map({ String(cString: $0) }) else { return nil }
            let refuse = MainActor.assumeIsolated {
                Unmanaged<DiskWatcher>.fromOpaque(context).takeUnretainedValue().isHeld(name)
            }
            guard refuse else { return nil }
            return Unmanaged.passRetained(DADissenterCreate(kCFAllocatorDefault, DAReturn(kDAReturnExclusiveAccess),
                                                            "BMC+ USB Maker is writing to this stick" as CFString))
        }, context)
    }

    /// The watcher lives as long as the app, so callbacks never outlive it.
    private nonisolated static func from(_ context: UnsafeMutableRawPointer?, _ body: @MainActor (DiskWatcher) -> Void) {
        guard let context else { return }
        MainActor.assumeIsolated { body(Unmanaged<DiskWatcher>.fromOpaque(context).takeUnretainedValue()) }
    }

    private func appeared(_ disk: DADisk) {
        guard let name = Self.name(of: disk) else { return }
        disks[name] = disk
        onChange?()
    }

    private func disappeared(_ disk: DADisk) {
        guard let name = Self.name(of: disk) else { return }
        disks[name] = nil
        onChange?()
    }

    private func isHeld(_ name: String) -> Bool {
        guard let heldName else { return false }
        return name == heldName || name.hasPrefix(heldName + "s")
    }

    // MARK: - Reading

    /// Every whole disk, described fresh from the system.
    public func wholeDisks() -> [Disk] {
        disks.keys.compactMap { describe($0) }.filter(\.isWhole).sorted { $0.bsdName < $1.bsdName }
    }

    /// Asks macOS again instead of trusting what was seen earlier.
    public func describe(_ name: String) -> Disk? {
        guard let disk = DADiskCreateFromBSDName(kCFAllocatorDefault, session, name),
              let info = DADiskCopyDescription(disk) as? [String: Any],
              let mediaID = Self.mediaID(of: disk) else { return nil }
        func value<T>(_ key: CFString) -> T? { info[key as String] as? T }

        let vendor = (value(kDADiskDescriptionDeviceVendorKey) as String? ?? "").trimmingCharacters(in: .whitespaces)
        let model = (value(kDADiskDescriptionDeviceModelKey) as String? ?? "").trimmingCharacters(in: .whitespaces)
        let label = [vendor, model].filter { !$0.isEmpty }.joined(separator: " ")
        return Disk(
            mediaID: mediaID,
            bsdName: name,
            name: label.isEmpty ? "USB stick" : label,
            size: (value(kDADiskDescriptionMediaSizeKey) as NSNumber?)?.uint64Value ?? 0,
            blockSize: (value(kDADiskDescriptionMediaBlockSizeKey) as NSNumber?)?.uint32Value ?? 0,
            connection: value(kDADiskDescriptionDeviceProtocolKey) ?? "",
            // Anything macOS doesn't say is treated as the unsafe answer.
            isInternal: value(kDADiskDescriptionDeviceInternalKey) ?? true,
            isRemovable: value(kDADiskDescriptionMediaRemovableKey) ?? false,
            isWritable: value(kDADiskDescriptionMediaWritableKey) ?? false,
            isWhole: value(kDADiskDescriptionMediaWholeKey) ?? false,
            volumes: volumeNames(on: name)
        )
    }

    private func volumeNames(on name: String) -> [String] {
        disks.filter { $0.key == name || $0.key.hasPrefix(name + "s") }.sorted { $0.key < $1.key }.compactMap { _, disk in
            let info = DADiskCopyDescription(disk) as? [String: Any]
            return info?[kDADiskDescriptionVolumeNameKey as String] as? String
        }.filter { !$0.isEmpty && $0 != "EFI" }
    }

    private static func name(of disk: DADisk) -> String? {
        DADiskGetBSDName(disk).map { String(cString: $0) }
    }

    private static func mediaID(of disk: DADisk) -> UInt64? {
        let media = DADiskCopyIOMedia(disk)
        guard media != 0 else { return nil }
        defer { IOObjectRelease(media) }
        var id: UInt64 = 0
        return IORegistryEntryGetRegistryEntryID(media, &id) == KERN_SUCCESS ? id : nil
    }

    // MARK: - Taking and giving back the stick

    /// Unmounts every volume on the disk, without force, and keeps it unmounted.
    public func hold(_ name: String) async throws {
        guard let disk = DADiskCreateFromBSDName(kCFAllocatorDefault, session, name) else { throw MakerError.stickChanged }
        heldName = name
        do {
            try await Self.perform { context in
                DADiskUnmount(disk, DADiskUnmountOptions(kDADiskUnmountOptionWhole), DiskWatcher.finished, context)
            }
        } catch {
            heldName = nil
            throw error
        }
    }

    /// Ejects the stick, so it is safe to pull out. Returns false if macOS kept it.
    public func ejectHeld() async -> Bool {
        guard let name = heldName else { return false }
        defer { heldName = nil }
        guard let disk = DADiskCreateFromBSDName(kCFAllocatorDefault, session, name) else { return false }
        do {
            try await Self.perform { context in
                DADiskEject(disk, DADiskEjectOptions(kDADiskEjectOptionDefault), DiskWatcher.finished, context)
            }
            return true
        } catch { return false }
    }

    public func releaseHeld() { heldName = nil }

    private final class Waiter {
        let continuation: CheckedContinuation<Void, Error>
        init(_ continuation: CheckedContinuation<Void, Error>) { self.continuation = continuation }
    }

    private static func perform(_ start: (UnsafeMutableRawPointer) -> Void) async throws {
        try await withCheckedThrowingContinuation { continuation in
            start(Unmanaged.passRetained(Waiter(continuation)).toOpaque())
        }
    }

    private nonisolated static let finished: @convention(c) (DADisk, DADissenter?, UnsafeMutableRawPointer?) -> Void = { _, dissenter, context in
        guard let context else { return }
        let waiter = Unmanaged<Waiter>.fromOpaque(context).takeRetainedValue()
        if let dissenter {
            let detail = DADissenterGetStatusString(dissenter) as String? ?? ""
            waiter.continuation.resume(throwing: MakerError.stickBusy(detail))
        } else {
            waiter.continuation.resume()
        }
    }
}

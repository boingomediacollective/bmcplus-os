import Foundation

/// What macOS says about one whole disk.
public struct Disk: Equatable, Identifiable, Sendable {
    /// Unique for each time a disk is plugged in, so "disk4" can never quietly
    /// come to mean a different disk between choosing it and writing to it.
    public var mediaID: UInt64
    public var bsdName: String
    public var name: String
    public var size: UInt64
    public var blockSize: UInt32
    public var connection: String
    public var isInternal: Bool
    public var isRemovable: Bool
    public var isWritable: Bool
    public var isWhole: Bool
    /// Names of the volumes on it, so the person can recognize the stick.
    public var volumes: [String]

    public var id: UInt64 { mediaID }
    public var rawDevicePath: String { "/dev/r" + bsdName }

    public init(mediaID: UInt64, bsdName: String, name: String, size: UInt64, blockSize: UInt32 = 512,
                connection: String, isInternal: Bool, isRemovable: Bool, isWritable: Bool = true,
                isWhole: Bool = true, volumes: [String] = []) {
        self.mediaID = mediaID
        self.bsdName = bsdName
        self.name = name
        self.size = size
        self.blockSize = blockSize
        self.connection = connection
        self.isInternal = isInternal
        self.isRemovable = isRemovable
        self.isWritable = isWritable
        self.isWhole = isWhole
        self.volumes = volumes
    }

    /// True when `other` is this same disk, still plugged in and unchanged.
    public func isSameDisk(as other: Disk) -> Bool {
        mediaID == other.mediaID && bsdName == other.bsdName && size == other.size
    }
}

/// Decides which disks may be erased. Everything not clearly a USB stick is out.
public enum DiskPolicy {
    /// Sticks above this are rare, and big drives are where people keep footage.
    public static let largestStick: UInt64 = 300_000_000_000

    public enum Verdict: Equatable, Sendable {
        case usable
        /// Shown, greyed out, with the reason.
        case refused(String)
        /// Not shown at all: the Mac's own disks, disk images and network disks.
        case hidden
    }

    public static func verdict(for disk: Disk, imageSize: UInt64?) -> Verdict {
        guard disk.isWhole, !disk.isInternal, disk.connection == "USB" else { return .hidden }
        guard isPlainDiskName(disk.bsdName) else { return .hidden }
        // USB sticks report removable media. External hard drives and SSDs do not.
        guard disk.isRemovable else { return .refused("External drive, not a stick") }
        guard disk.size > 0 else { return .hidden } // an empty card reader
        guard disk.size <= largestStick else { return .refused("Too big to be a USB stick") }
        guard disk.isWritable else { return .refused("Locked against writing") }
        guard disk.blockSize == 512 else { return .refused("This type of stick can't start a laptop") }
        if let imageSize, disk.size < imageSize {
            return .refused("Too small, needs \(ByteText.size(imageSize))")
        }
        return .usable
    }

    /// "disk" and a number: never a partition such as disk4s1, never a path.
    static func isPlainDiskName(_ name: String) -> Bool {
        guard name.hasPrefix("disk") else { return false }
        let number = name.dropFirst(4)
        return !number.isEmpty && number.allSatisfy { $0.isASCII && $0.isNumber }
    }
}

public enum ByteText {
    public static func size(_ bytes: UInt64) -> String {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        return formatter.string(fromByteCount: Int64(clamping: bytes))
    }
}

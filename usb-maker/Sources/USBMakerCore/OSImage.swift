import CryptoKit
import Foundation

/// The small file that travels beside the OS image.
public struct ImageManifest: Codable, Equatable, Sendable {
    public var name: String
    public var version: String
    public var file: String
    public var size: UInt64
    public var sha256: String
}

/// A bmcOS image that is ready to copy onto a stick.
public struct OSImage: Equatable, Sendable {
    public var url: URL
    public var size: UInt64
    public var version: String?
    /// Nil when there was no manifest beside the file.
    public var sha256: String?

    public init(url: URL, size: UInt64, version: String?, sha256: String?) {
        self.url = url
        self.size = size
        self.version = version
        self.sha256 = sha256
    }

    public var title: String { version.map { "bmcOS \($0)" } ?? url.lastPathComponent }

    /// Reads the image's details and checks that it could start a laptop.
    public static func open(_ url: URL) throws -> OSImage {
        guard let handle = try? FileHandle(forReadingFrom: url) else { throw MakerError.imageUnreadable }
        defer { try? handle.close() }
        guard let size = try? handle.seekToEnd(), (try? handle.seek(toOffset: 0)) != nil,
              let head = try? handle.read(upToCount: 1024) else { throw MakerError.imageUnreadable }
        guard isStartable(head: head) else { throw MakerError.imageNotStartable }

        let manifestURL = url.deletingPathExtension().appendingPathExtension("json")
        guard let data = try? Data(contentsOf: manifestURL) else {
            return OSImage(url: url, size: size, version: nil, sha256: nil)
        }
        guard let manifest = try? JSONDecoder().decode(ImageManifest.self, from: data),
              manifest.file == url.lastPathComponent, manifest.size == size,
              isSHA256(manifest.sha256) else { throw MakerError.imageDamaged }
        return OSImage(url: url, size: size, version: manifest.version, sha256: manifest.sha256.lowercased())
    }

    /// The image packed inside the app, if this copy of the app has one.
    public static func bundled(in resources: URL?) -> OSImage? {
        guard let resources,
              let files = try? FileManager.default.contentsOfDirectory(at: resources, includingPropertiesForKeys: nil)
        else { return nil }
        let images = files.filter { isImageName($0.lastPathComponent) && ["img", "iso"].contains($0.pathExtension) }
        return images.compactMap { try? open($0) }.first { $0.sha256 != nil }
    }

    /// The OS was first called BMC+ OS, so both file names are accepted.
    static func isImageName(_ name: String) -> Bool { name.hasPrefix("bmcos-") || name.hasPrefix("bmcplus-os-") }

    /// A disk image that starts from USB has a partition table in its first
    /// sectors. A plain disc image has zeros there and would not start.
    static func isStartable(head: Data) -> Bool {
        let bytes = [UInt8](head)
        guard bytes.count >= 1024, bytes[510] == 0x55, bytes[511] == 0xAA else { return false }
        let hasPartition = stride(from: 446, to: 510, by: 16).contains { bytes[$0 + 4] != 0 }
        let hasGPT = Array(bytes[512..<520]) == Array("EFI PART".utf8)
        return hasPartition || hasGPT
    }

    static func isSHA256(_ text: String) -> Bool {
        text.count == 64 && text.allSatisfy { $0.isHexDigit }
    }
}

extension SHA256.Digest {
    var hex: String { map { String(format: "%02x", $0) }.joined() }
}

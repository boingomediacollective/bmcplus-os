import CryptoKit
import XCTest
@testable import USBMakerCore

final class DiskPolicyTests: XCTestCase {
    private let imageSize: UInt64 = 2_000_000_000

    private func stick(_ change: (inout Disk) -> Void = { _ in }) -> Disk {
        var disk = Disk(mediaID: 7, bsdName: "disk4", name: "SanDisk Ultra", size: 32_000_000_000,
                        connection: "USB", isInternal: false, isRemovable: true)
        change(&disk)
        return disk
    }

    private func verdict(_ change: (inout Disk) -> Void = { _ in }) -> DiskPolicy.Verdict {
        DiskPolicy.verdict(for: stick(change), imageSize: imageSize)
    }

    func testOrdinaryStickIsUsable() { XCTAssertEqual(verdict(), .usable) }

    func testTheMacsOwnDiskIsNeverShown() {
        XCTAssertEqual(verdict { $0.isInternal = true }, .hidden)
        XCTAssertEqual(verdict { $0.connection = "Apple Fabric" }, .hidden)
    }

    func testDiskImagesAndOtherConnectionsAreNeverShown() {
        for connection in ["Virtual Interface", "Disk Image", "Thunderbolt", "SATA", "PCI-Express", ""] {
            XCTAssertEqual(verdict { $0.connection = connection }, .hidden, connection)
        }
    }

    func testPartitionsAndOddNamesAreNeverShown() {
        XCTAssertEqual(verdict { $0.isWhole = false }, .hidden)
        for name in ["disk4s1", "disk", "../disk4", "rdisk4", "disk4 "] {
            XCTAssertEqual(verdict { $0.bsdName = name }, .hidden, name)
        }
    }

    func testExternalDriveIsRefused() {
        XCTAssertEqual(verdict { $0.isRemovable = false }, .refused("External drive, not a stick"))
    }

    func testHugeLockedAndSmallSticksAreRefused() {
        XCTAssertEqual(verdict { $0.size = 1_000_000_000_000 }, .refused("Too big to be a USB stick"))
        XCTAssertEqual(verdict { $0.isWritable = false }, .refused("Locked against writing"))
        guard case .refused(let reason) = verdict({ $0.size = 1_000_000_000 }) else { return XCTFail("small stick allowed") }
        XCTAssertTrue(reason.hasPrefix("Too small"))
    }

    func testEmptyCardReaderIsHidden() { XCTAssertEqual(verdict { $0.size = 0 }, .hidden) }

    func testReplacedDiskWithTheSameNameIsNotTheSameDisk() {
        XCTAssertFalse(stick().isSameDisk(as: stick { $0.mediaID = 8 }))
        XCTAssertFalse(stick().isSameDisk(as: stick { $0.size += 512 }))
        XCTAssertTrue(stick().isSameDisk(as: stick { $0.volumes = ["PHOTOS"] }))
    }
}

final class ImageAndWriterTests: XCTestCase {
    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws { try FileManager.default.removeItem(at: folder) }

    /// Random bytes with a partition table, like a real image.
    private func imageData(_ size: Int) -> Data {
        var bytes = [UInt8](repeating: 0, count: size)
        for index in bytes.indices { bytes[index] = UInt8.random(in: 0...255) }
        bytes[450] = 0x0C
        bytes[510] = 0x55
        bytes[511] = 0xAA
        return Data(bytes)
    }

    @discardableResult
    private func makeImage(_ data: Data, sha: String? = nil, manifest: Bool = true) throws -> URL {
        let url = folder.appendingPathComponent("bmcos-0.1.0-x86_64.img")
        try data.write(to: url)
        if manifest {
            let info = ImageManifest(name: "bmcOS", version: "0.1.0", file: url.lastPathComponent,
                                     size: UInt64(data.count), sha256: sha ?? SHA256.hash(data: data).hex)
            try JSONEncoder().encode(info).write(to: url.deletingPathExtension().appendingPathExtension("json"))
        }
        return url
    }

    /// A plain file standing in for a stick, full of old data.
    private func makeStick(_ size: Int) throws -> (URL, Int32) {
        let url = folder.appendingPathComponent("stick")
        try Data(repeating: 0xEE, count: size).write(to: url)
        return (url, open(url.path, O_RDWR))
    }

    func testManifestIsRead() throws {
        let image = try OSImage.open(makeImage(imageData(8192)))
        XCTAssertEqual(image.version, "0.1.0")
        XCTAssertNotNil(image.sha256)
        XCTAssertEqual(OSImage.bundled(in: folder)?.version, "0.1.0")
    }

    func testBothImageNamesAreAccepted() {
        XCTAssertTrue(OSImage.isImageName("bmcos-0.1.0-x86_64.img"))
        XCTAssertTrue(OSImage.isImageName("bmcplus-os-0.1.0-x86_64.img"))
        XCTAssertFalse(OSImage.isImageName("windows.iso"))
    }

    func testImageWithoutManifestIsNeverUsedAsTheBundledOne() throws {
        let image = try OSImage.open(makeImage(imageData(8192), manifest: false))
        XCTAssertNil(image.sha256)
        XCTAssertNil(OSImage.bundled(in: folder))
    }

    func testFileThatCannotStartIsRefused() throws {
        let url = try makeImage(Data(repeating: 0, count: 8192))
        XCTAssertThrowsError(try OSImage.open(url)) { XCTAssertEqual($0 as? MakerError, .imageNotStartable) }
    }

    func testCutOffDownloadIsRefused() throws {
        let data = imageData(8192)
        let url = try makeImage(data)
        try data.prefix(4096).write(to: url)
        XCTAssertThrowsError(try OSImage.open(url)) { XCTAssertEqual($0 as? MakerError, .imageDamaged) }
    }

    func testDamagedImageIsCaughtBeforeWriting() throws {
        let image = try OSImage.open(makeImage(imageData(8192), sha: String(repeating: "a", count: 64)))
        let writer = StickWriter(image: image, progress: { _ in }, isCancelled: { false })
        XCTAssertThrowsError(try writer.checkImage()) { XCTAssertEqual($0 as? MakerError, .imageDamaged) }
    }

    func testCopyIsExactAndOldPartitionTableAtTheEndIsGone() throws {
        // Not a multiple of the chunk or of 512, to cover the odd last piece.
        let data = imageData(9 * 1024 * 1024 + 700)
        let image = try OSImage.open(makeImage(data))
        let size = 16 * 1024 * 1024
        let (stick, fd) = try makeStick(size)
        defer { close(fd) }
        var phases: [WriteProgress.Phase] = []
        let writer = StickWriter(image: image, progress: { if phases.last != $0.phase { phases.append($0.phase) } },
                                 isCancelled: { false })
        try writer.write(to: fd, deviceSize: UInt64(size), hash: writer.checkImage())
        let result = try Data(contentsOf: stick)
        XCTAssertEqual(result.count, size)
        XCTAssertEqual(result.prefix(data.count), data)
        XCTAssertEqual(result.suffix(1024 * 1024), Data(repeating: 0, count: 1024 * 1024))
        XCTAssertEqual(phases, [.checking, .writing, .verifying])
    }

    func testImageThatExactlyFillsTheStick() throws {
        let data = imageData(6 * 1024 * 1024)
        let image = try OSImage.open(makeImage(data))
        let (stick, fd) = try makeStick(data.count)
        defer { close(fd) }
        let writer = StickWriter(image: image, progress: { _ in }, isCancelled: { false })
        try writer.write(to: fd, deviceSize: UInt64(data.count), hash: writer.checkImage())
        XCTAssertEqual(try Data(contentsOf: stick), data)
    }

    func testStoppingHalfwayLeavesNoStartOfDisk() throws {
        let image = try OSImage.open(makeImage(imageData(12 * 1024 * 1024)))
        let size = 16 * 1024 * 1024
        let (stick, fd) = try makeStick(size)
        defer { close(fd) }
        var wrote = false
        let writer = StickWriter(image: image, progress: { if $0.phase == .writing { wrote = true } }, isCancelled: { wrote })
        XCTAssertThrowsError(try writer.write(to: fd, deviceSize: UInt64(size), hash: "")) {
            XCTAssertEqual($0 as? MakerError, .cancelled)
        }
        XCTAssertEqual(try Data(contentsOf: stick).prefix(1024), Data(repeating: 0, count: 1024))
    }

    func testWrongReadBackIsReported() throws {
        let image = try OSImage.open(makeImage(imageData(8192)))
        let (_, fd) = try makeStick(4 * 1024 * 1024)
        defer { close(fd) }
        let writer = StickWriter(image: image, progress: { _ in }, isCancelled: { false })
        XCTAssertThrowsError(try writer.write(to: fd, deviceSize: 4 * 1024 * 1024, hash: "different")) {
            XCTAssertEqual($0 as? MakerError, .copyMismatch)
        }
    }

    func testTooSmallStickIsLeftAlone() throws {
        let image = try OSImage.open(makeImage(imageData(8192)))
        let (stick, fd) = try makeStick(4096)
        defer { close(fd) }
        let writer = StickWriter(image: image, progress: { _ in }, isCancelled: { false })
        XCTAssertThrowsError(try writer.write(to: fd, deviceSize: 4096, hash: ""))
        XCTAssertEqual(try Data(contentsOf: stick), Data(repeating: 0xEE, count: 4096))
    }
}

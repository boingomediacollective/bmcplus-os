// Runs the app's real write path against a disk image attached as a disk.
// Used by CI as root, because nobody is there to type a password.
//   sudo usbmaker-selftest <disk name> <image>
import Foundation
import USBMakerCore

guard CommandLine.arguments.count == 3 else {
    print("usage: usbmaker-selftest <disk name> <image>")
    exit(64)
}
let diskName = CommandLine.arguments[1]
let imageURL = URL(fileURLWithPath: CommandLine.arguments[2])

func fail(_ message: String) -> Never {
    print("FAILED: \(message)")
    exit(1)
}

Task { @MainActor in
    guard let watcher = DiskWatcher() else { fail("no disk session") }
    try? await Task.sleep(nanoseconds: 2_000_000_000)

    let all = watcher.wholeDisks()
    print("Disks on this Mac:")
    for disk in all {
        print("  \(disk.bsdName) \(disk.name) \(disk.size) [\(disk.connection)] internal=\(disk.isInternal)",
              "removable=\(disk.isRemovable) volumes=\(disk.volumes) -> \(DiskPolicy.verdict(for: disk, imageSize: nil))")
    }
    // This Mac has no USB stick, so the app must offer nothing at all.
    guard !all.isEmpty else { fail("no disks were seen") }
    guard !all.contains(where: { DiskPolicy.verdict(for: $0, imageSize: nil) == .usable }) else {
        fail("a disk that is not a USB stick would be offered")
    }
    guard let target = watcher.describe(diskName) else { fail("\(diskName) not found") }
    guard target.connection != "USB", !target.isInternal || target.connection.contains("Virtual") || target.connection.contains("Image") else {
        fail("\(diskName) is a real disk, refusing")
    }

    do {
        let image = try OSImage.open(imageURL)

        // The app's own rules must refuse this disk.
        do {
            _ = try await StickMaker(watcher: watcher).make(target, from: image, cancel: CancelFlag()) { _ in }
            fail("the app's rules allowed a disk image")
        } catch MakerError.stickChanged {
            print("App rules refused the disk image, as they should")
        }

        // A disk that was swapped after it was chosen must be refused too.
        let maker = StickMaker(watcher: watcher) { disk, _ in disk.bsdName == diskName }
        var swapped = target
        swapped.mediaID += 1
        do {
            _ = try await maker.make(swapped, from: image, cancel: CancelFlag()) { _ in }
            fail("a swapped disk was written")
        } catch MakerError.stickChanged {
            print("Swapped disk refused, as it should be")
        }

        let ejected = try await maker.make(target, from: image, cancel: CancelFlag()) { progress in
            if progress.done == progress.total { print("  finished \(progress.phase)") }
        }
        print("Write path finished, ejected: \(ejected)")
        exit(0)
    } catch {
        fail("\(error)")
    }
}
dispatchMain()

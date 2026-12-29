// Saves a picture of every screen, with made-up sticks, for design review.
//   usbmaker-snapshots <Resources folder> <output folder>
import AppKit
import SwiftUI
import USBMakerCore
import USBMakerUI

let resources = URL(fileURLWithPath: CommandLine.arguments[1])
let output = URL(fileURLWithPath: CommandLine.arguments[2])

@MainActor func run() {
    Theme.resources = resources
    Theme.registerFonts()
    let stick = Disk(mediaID: 1, bsdName: "disk4", name: "SanDisk Ultra", size: 30_752_000_000, connection: "USB",
                     isInternal: false, isRemovable: true, volumes: ["PHOTOS"])
    let drive = Disk(mediaID: 2, bsdName: "disk5", name: "Samsung T7", size: 1_000_204_886_016, connection: "USB",
                     isInternal: false, isRemovable: false, volumes: ["Footage"])
    let image = OSImage(url: URL(fileURLWithPath: "/bmcplus-os-0.1.0-x86_64.img"), size: 1_640_000_000,
                        version: "0.1.0", sha256: String(repeating: "0", count: 64))
    let rows = [AppModel.Row(disk: stick, problem: nil), .init(disk: drive, problem: "External drive, not a stick")]

    func save(_ name: String, _ change: (AppModel) -> Void) {
        let model = AppModel(live: false)
        model.image = image
        change(model)
        let view = NSHostingView(rootView: RootView(model: model))
        view.frame = CGRect(origin: .zero, size: RootView.size)
        let window = NSWindow(contentRect: view.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = view
        view.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(RootView.size.width) * 2,
                                      pixelsHigh: Int(RootView.size.height) * 2, bitsPerSample: 8, samplesPerPixel: 4,
                                      hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        bitmap.size = RootView.size
        view.cacheDisplay(in: view.bounds, to: bitmap)
        try! bitmap.representation(using: .png, properties: [:])!.write(to: output.appendingPathComponent(name + ".png"))
    }

    save("1-plug-in") { _ in }
    save("2-choose") { $0.rows = rows; $0.selection = 1 }
    save("3-confirm") { $0.stage = .confirm(stick) }
    save("4-writing") {
        $0.stage = .working(stick, WriteProgress(phase: .writing, done: 705_000_000, total: 1_640_000_000))
        $0.minutesLeft = 2
    }
    save("5-ready") { $0.stage = .done(ejected: true) }
    save("6-blocked") { $0.stage = .failed(.accessRefused) }
    save("7-no-file") { $0.image = nil; $0.rows = rows }
}

_ = NSApplication.shared
MainActor.assumeIsolated { run() }

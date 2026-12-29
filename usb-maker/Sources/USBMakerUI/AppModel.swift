import AppKit
import SwiftUI
import USBMakerCore

@MainActor
public final class AppModel: ObservableObject {
    public enum Stage: Equatable {
        case choose
        case confirm(Disk)
        case working(Disk, WriteProgress?)
        case done(ejected: Bool)
        case failed(MakerError)
    }

    public struct Row: Identifiable, Equatable {
        public var disk: Disk
        /// Why it can't be used, or nil when it can.
        public var problem: String?
        public var id: UInt64 { disk.mediaID }
        public init(disk: Disk, problem: String?) {
            self.disk = disk
            self.problem = problem
        }
    }

    @Published public var stage: Stage = .choose
    @Published public var image: OSImage?
    @Published public var imageProblem: MakerError?
    @Published public var rows: [Row] = []
    @Published public var selection: UInt64?
    @Published public var minutesLeft: Int?
    @Published public var isStopping = false

    private var watcher: DiskWatcher?
    private var cancel = CancelFlag()
    private var writingSince: Date?

    /// `live: false` is for pictures of the screens, with no disks involved.
    public init(live: Bool = true) {
        guard live else { return }
        image = OSImage.bundled(in: Bundle.main.resourceURL)
        watcher = DiskWatcher()
        watcher?.onChange = { [weak self] in self?.refresh() }
    }

    public var isWorking: Bool {
        if case .working = stage { return true }
        return false
    }

    public var selected: Disk? {
        rows.first { $0.id == selection && $0.problem == nil }?.disk
    }

    func refresh() {
        guard let watcher, !isWorking else { return }
        rows = watcher.wholeDisks().compactMap { disk in
            switch DiskPolicy.verdict(for: disk, imageSize: image?.size) {
            case .usable: return Row(disk: disk, problem: nil)
            case .refused(let reason): return Row(disk: disk, problem: reason)
            case .hidden: return nil
            }
        }.sorted { ($0.problem == nil ? 0 : 1) < ($1.problem == nil ? 0 : 1) }
        // Never picked for the person, even when there is only one.
        if selected == nil { selection = nil }
        if case .confirm(let disk) = stage, !rows.contains(where: { $0.disk.isSameDisk(as: disk) && $0.problem == nil }) {
            stage = .choose
        }
    }

    func chooseImage() {
        let panel = NSOpenPanel()
        panel.message = "Choose the BMC+ OS file"
        panel.prompt = "Choose"
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            image = try OSImage.open(url)
            imageProblem = nil
        } catch {
            imageProblem = error as? MakerError ?? .imageUnreadable
        }
        refresh()
    }

    func askToErase() {
        guard image != nil, let selected else { return }
        stage = .confirm(selected)
    }

    func start(_ disk: Disk) {
        guard let watcher, let image else { return }
        cancel = CancelFlag()
        isStopping = false
        minutesLeft = nil
        writingSince = nil
        stage = .working(disk, nil)
        let flag = cancel
        Task {
            // The Mac must not fall asleep in the middle of a copy.
            let activity = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .idleSystemSleepDisabled],
                                                                 reason: "Writing BMC+ OS to a USB stick")
            defer { ProcessInfo.processInfo.endActivity(activity) }
            do {
                let ejected = try await StickMaker(watcher: watcher).make(disk, from: image, cancel: flag) { progress in
                    DispatchQueue.main.async { MainActor.assumeIsolated { self.show(progress, for: disk) } }
                }
                stage = .done(ejected: ejected)
            } catch {
                stage = .failed(error as? MakerError ?? .writeFailed(error.localizedDescription))
            }
            refresh()
        }
    }

    private func show(_ progress: WriteProgress, for disk: Disk) {
        guard isWorking else { return }
        stage = .working(disk, progress)
        guard progress.phase == .writing else {
            minutesLeft = nil
            return
        }
        let since = writingSince ?? Date()
        writingSince = since
        let elapsed = Date().timeIntervalSince(since)
        // Early speeds are misleading, so wait before showing a time.
        guard elapsed > 8, progress.fraction > 0.02 else { return }
        minutesLeft = Int((elapsed / progress.fraction * (1 - progress.fraction) / 60).rounded(.up))
    }

    public func stop() {
        isStopping = true
        cancel.set()
    }

    func startOver() {
        selection = nil
        stage = .choose
        refresh()
    }
}

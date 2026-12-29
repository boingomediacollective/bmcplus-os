import SwiftUI
import USBMakerCore

public struct RootView: View {
    @ObservedObject var model: AppModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    public static let size = CGSize(width: 920, height: 600)

    public init(model: AppModel) { self.model = model }

    public var body: some View {
        ZStack(alignment: .topLeading) {
            backdrop
            VStack(alignment: .leading, spacing: 0) { screen }
                .padding(28)
                .frame(width: 440, height: 488, alignment: .topLeading)
                .background(panel)
                .padding(.leading, 44)
                .padding(.top, 64)
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .clipped()
        .preferredColorScheme(.dark)
    }

    private var backdrop: some View {
        ZStack {
            Theme.picture("wall.jpg").resizable().scaledToFill()
            Theme.picture("glass-plus.png").resizable().scaledToFit()
                .frame(height: 640)
                .offset(x: 230, y: 20)
            Theme.picture("logo.png").resizable().scaledToFit()
                .frame(width: 92)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                .padding(26)
                .accessibilityLabel("BMC+")
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .accessibilityElement(children: .ignore)
    }

    private var panel: some View {
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
        return shape.fill(Theme.panel.opacity(0.94))
            .overlay(shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.3), .white.opacity(0.07)],
                                                       startPoint: .top, endPoint: .bottom)))
            .shadow(color: .black.opacity(0.45), radius: 30, y: 16)
    }

    @ViewBuilder private var screen: some View {
        switch model.stage {
        case .choose: ChooseScreen(model: model)
        case .confirm(let disk): ConfirmScreen(model: model, disk: disk)
        case .working(let disk, let progress): WorkingScreen(model: model, disk: disk, progress: progress)
        case .done(let ejected): DoneScreen(model: model, ejected: ejected)
        case .failed(let error): FailedScreen(model: model, error: error)
        }
    }
}

private struct Heading: View {
    let title: String
    let text: String
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(Theme.font(27, "SemiBold")).foregroundStyle(Theme.ink).kerning(-0.5)
                .accessibilityAddTraits(.isHeader)
            Text(text).font(Theme.font(14)).foregroundStyle(Theme.quiet).lineSpacing(3)
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

private struct Fact: View {
    let name: String
    let value: String
    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text(name).font(Theme.font(14)).foregroundStyle(Theme.quiet)
                Spacer(minLength: 20)
                Text(value).font(Theme.font(14, "Medium")).foregroundStyle(Theme.ink)
                    .lineLimit(2).multilineTextAlignment(.trailing)
            }
            .padding(.vertical, 12)
            Theme.line.frame(height: 1)
        }
        .accessibilityElement(children: .combine)
    }
}

private struct ChooseScreen: View {
    @ObservedObject var model: AppModel

    var body: some View {
        Heading(title: "Make a BMC+ OS stick",
                text: "Choose the USB stick to use. Everything on it will be erased.")
        Group {
            if model.rows.isEmpty { empty } else { list }
        }
        .padding(.top, 20)
        Spacer(minLength: 12)
        imageLine.padding(.bottom, 16)
        Button("Continue") { model.askToErase() }
            .buttonStyle(MainButton())
            .disabled(model.selected == nil || model.image == nil)
            .keyboardShortcut(.defaultAction)
    }

    private var empty: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Plug in a USB stick").font(Theme.font(16, "Medium")).foregroundStyle(Theme.ink)
            Text(model.image.map { "It needs at least \(ByteText.size($0.size)). It shows up here by itself." }
                 ?? "It shows up here by itself.")
                .font(Theme.font(13)).foregroundStyle(Theme.quiet)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
            .strokeBorder(Color.white.opacity(0.2), style: StrokeStyle(lineWidth: 1, dash: [5, 5])))
    }

    @ViewBuilder private var list: some View {
        let rows = VStack(spacing: 8) { ForEach(model.rows) { StickRow(model: model, row: $0) } }
        if model.rows.count > 3 { ScrollView { rows }.frame(maxHeight: 214) } else { rows }
    }

    private var imageLine: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(model.image.map { "\($0.title), \(ByteText.size($0.size))" } ?? "This app needs the BMC+ OS file")
                    .font(Theme.font(13)).foregroundStyle(Theme.quiet).lineLimit(1).truncationMode(.middle)
                Spacer()
                Button(model.image == nil ? "Choose file" : "Use another file") { model.chooseImage() }
                    .buttonStyle(LinkButton())
            }
            if let problem = model.imageProblem {
                Text("\(problem.title). \(problem.advice)")
                    .font(Theme.font(12)).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
            } else if let image = model.image, image.sha256 == nil {
                Text("There's no checksum beside this file, so a bad download can't be spotted.")
                    .font(Theme.font(12)).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

private struct StickRow: View {
    @ObservedObject var model: AppModel
    let row: AppModel.Row

    private var isSelected: Bool { model.selection == row.id && row.problem == nil }

    var body: some View {
        Button { model.selection = row.id } label: {
            HStack(spacing: 14) {
                Image(systemName: row.problem == nil ? "mediastick" : "externaldrive")
                    .font(.system(size: 20)).frame(width: 26)
                VStack(alignment: .leading, spacing: 3) {
                    Text(row.disk.name).font(Theme.font(15, "Medium")).lineLimit(1)
                    Text(row.problem ?? detail).font(Theme.font(12.5)).opacity(0.8).lineLimit(1)
                }
                Spacer(minLength: 8)
                Text(ByteText.size(row.disk.size)).font(Theme.font(14, "Medium"))
            }
            .foregroundStyle(isSelected ? Color.white : Theme.ink)
            .padding(.horizontal, 16)
            .frame(height: 64)
            .background(isSelected ? Theme.blue : Color.white.opacity(0.06),
                        in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(row.problem != nil)
        .opacity(row.problem == nil ? 1 : 0.55)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var detail: String {
        row.disk.volumes.isEmpty ? "No named volumes" : "Holds " + row.disk.volumes.joined(separator: ", ")
    }
}

private struct ConfirmScreen: View {
    @ObservedObject var model: AppModel
    let disk: Disk

    var body: some View {
        Heading(title: "Erase this stick?",
                text: "Every file on it is deleted for good. Copy anything you want to keep to your Mac first.")
        VStack(spacing: 0) {
            Theme.line.frame(height: 1)
            Fact(name: "Stick", value: disk.name)
            Fact(name: "Size", value: ByteText.size(disk.size))
            Fact(name: "On it now", value: disk.volumes.isEmpty ? "No named volumes" : disk.volumes.joined(separator: ", "))
            Fact(name: "Will become", value: model.image?.title ?? "BMC+ OS")
        }
        .padding(.top, 22)
        Text("macOS asks for your Mac password next. It unlocks this stick only.")
            .font(Theme.font(13)).foregroundStyle(Theme.quiet).padding(.top, 16)
            .fixedSize(horizontal: false, vertical: true)
        Spacer(minLength: 12)
        HStack(spacing: 10) {
            Button("Go back") { model.stage = .choose }
                .buttonStyle(QuietButton()).keyboardShortcut(.cancelAction)
            // No Return shortcut here: erasing takes a real click.
            Button("Erase and write") { model.start(disk) }.buttonStyle(MainButton())
        }
    }
}

private struct WorkingScreen: View {
    @ObservedObject var model: AppModel
    let disk: Disk
    let progress: WriteProgress?

    private let steps: [(WriteProgress.Phase, String)] = [
        (.checking, "Check the BMC+ OS file"), (.writing, "Write it to the stick"), (.verifying, "Read it back and compare"),
    ]

    var body: some View {
        Heading(title: title, text: "Keep the stick plugged in and your Mac open.")
        Text(percent).font(Theme.font(76, "SemiBold")).kerning(-3).monospacedDigit()
            .foregroundStyle(Theme.ink).padding(.top, 24)
            .accessibilityLabel("\(percent) done")
        GeometryReader { space in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.13))
                Capsule().fill(Theme.brightBlue).frame(width: max(6, space.size.width * (progress?.fraction ?? 0)))
            }
        }
        .frame(height: 6).padding(.top, 8).accessibilityHidden(true)
        Text(detail).font(Theme.font(13)).foregroundStyle(Theme.quiet).padding(.top, 12)
        VStack(alignment: .leading, spacing: 12) {
            ForEach(steps, id: \.1) { phase, name in stepLine(phase, name) }
        }
        .padding(.top, 24)
        Spacer(minLength: 12)
        Button(model.isStopping ? "Stopping" : "Stop") { model.stop() }
            .buttonStyle(QuietButton()).disabled(model.isStopping)
    }

    private var title: String {
        switch progress?.phase {
        case nil, .checking: return "Checking the file"
        case .writing: return "Writing BMC+ OS"
        case .verifying: return "Checking the stick"
        }
    }

    private var percent: String { "\(Int((progress?.fraction ?? 0) * 100))%" }

    private var detail: String {
        guard let progress, progress.phase != .checking else { return "Nothing has been erased yet" }
        let amount = "\(ByteText.size(progress.done)) of \(ByteText.size(progress.total))"
        guard let minutes = model.minutesLeft else { return amount }
        return amount + (minutes <= 1 ? ", about a minute left" : ", about \(minutes) minutes left")
    }

    private func stepLine(_ phase: WriteProgress.Phase, _ name: String) -> some View {
        let current = progress?.phase ?? .checking
        let isDone = phase.rawValue < current.rawValue
        let isNow = phase == current
        return HStack(spacing: 10) {
            Image(systemName: isDone ? "checkmark.circle.fill" : (isNow ? "circle.inset.filled" : "circle"))
                .font(.system(size: 14))
                .foregroundStyle(isNow ? Theme.brightBlue : Theme.quiet)
            Text(name).font(Theme.font(14, isNow ? "Medium" : "Regular"))
                .foregroundStyle(isNow ? Theme.ink : Theme.quiet)
        }
        .accessibilityElement(children: .combine)
        .accessibilityValue(isDone ? "Done" : (isNow ? "In progress" : "Not started"))
    }
}

private struct DoneScreen: View {
    @ObservedObject var model: AppModel
    let ejected: Bool

    private var steps: [String] {
        [ejected ? "Pull the stick out. It's already ejected." : "Eject the stick in Finder, then pull it out.",
         "Turn the Gateway off, plug the stick in, and connect the charger.",
         "Turn it on and tap F7 over and over until the boot menu shows.",
         "Pick the USB stick with the arrow keys and press Enter."]
    }

    var body: some View {
        Heading(title: "Your stick is ready", text: "It was read back and matches BMC+ OS exactly.")
        VStack(alignment: .leading, spacing: 16) {
            ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
                HStack(alignment: .firstTextBaseline, spacing: 14) {
                    Text("\(index + 1)").font(Theme.font(14, "SemiBold")).foregroundStyle(Theme.brightBlue)
                        .frame(width: 12, alignment: .leading)
                    Text(step).font(Theme.font(15)).foregroundStyle(Theme.ink).lineSpacing(3)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .combine)
            }
        }
        .padding(.top, 26)
        Text("Starting from the stick doesn't change Windows on the Gateway.")
            .font(Theme.font(13)).foregroundStyle(Theme.quiet).padding(.top, 22)
        Spacer(minLength: 12)
        HStack(spacing: 10) {
            Button("Make another") { model.startOver() }.buttonStyle(QuietButton())
            Button("Quit") { NSApplication.shared.terminate(nil) }
                .buttonStyle(MainButton()).keyboardShortcut(.defaultAction)
        }
    }
}

private struct FailedScreen: View {
    @ObservedObject var model: AppModel
    let error: MakerError

    var body: some View {
        Heading(title: error.title, text: error.advice)
        Spacer(minLength: 12)
        Button("Back to sticks") { model.startOver() }
            .buttonStyle(MainButton()).keyboardShortcut(.defaultAction)
    }
}

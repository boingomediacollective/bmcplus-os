import Foundation

public enum MakerError: Error, Equatable {
    case imageUnreadable
    case imageNotStartable
    case imageDamaged
    case stickChanged
    case stickBusy(String)
    case passwordCancelled
    case accessRefused
    case stickTooSmall
    case writeFailed(String)
    case readBackFailed(String)
    case copyMismatch
    case cancelled
    case cancelledEarly

    /// What happened.
    public var title: String {
        switch self {
        case .imageUnreadable: return "The BMC+ OS file can't be read"
        case .imageNotStartable: return "That file isn't BMC+ OS"
        case .imageDamaged: return "The BMC+ OS file is damaged"
        case .stickChanged: return "The stick was unplugged or swapped"
        case .stickBusy: return "The stick is in use"
        case .passwordCancelled, .cancelledEarly: return "Nothing was erased"
        case .accessRefused: return "macOS blocked access to the stick"
        case .stickTooSmall: return "The stick is too small"
        case .writeFailed: return "Writing stopped"
        case .readBackFailed, .copyMismatch: return "The copy on the stick isn't right"
        case .cancelled: return "Stopped"
        }
    }

    /// What to do about it.
    public var advice: String {
        switch self {
        case .imageUnreadable:
            return "Check that the file is still where it was, then choose it again."
        case .imageNotStartable:
            return "Choose the file that ends in .img and starts with bmcplus-os."
        case .imageDamaged:
            return "It doesn't match its checksum, so nothing was written. Download it again."
        case .stickChanged:
            return "Nothing was written to any other disk. Plug the stick in and choose it again."
        case .stickBusy(let detail):
            return "Close any files or windows open from the stick, then try again." + (detail.isEmpty ? "" : " macOS says: \(detail)")
        case .passwordCancelled:
            return "macOS needs your Mac password before this app can write to the stick."
        case .cancelledEarly:
            return "You stopped before the stick was touched. Its files are still there."
        case .accessRefused:
            return "In System Settings, open Privacy & Security, then Files & Folders, and turn on Removable Volumes for BMC+ USB Maker. Then try again."
        case .stickTooSmall:
            return "Use a stick with more space."
        case .writeFailed(let detail):
            return "The stick can't start BMC+ OS yet. Plug it straight into the Mac and try again. If it fails twice, use another stick. (\(detail))"
        case .readBackFailed(let detail):
            return "The stick couldn't be read back. Try again, and if it fails twice, use another stick. (\(detail))"
        case .copyMismatch:
            return "What was read back is different from what was written. The stick may be worn out, so use another one."
        case .cancelled:
            return "The stick can't start BMC+ OS, and its old files are gone. Write it again to use it."
        }
    }
}

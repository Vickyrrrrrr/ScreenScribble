import AppKit
import CoreGraphics
import Foundation

/// Lightweight snapshot of a connected display identified by a persistent hardware UUID when available.
struct DisplayInfo: Identifiable, Equatable, Sendable {
    let id: String
    let displayID: CGDirectDisplayID
    let name: String
    let width: Int
    let height: Int
    let isMain: Bool

    var subtitle: String {
        isMain ? "\(width) × \(height) · Main" : "\(width) × \(height)"
    }

    @MainActor
    static func connectedDisplays() -> [DisplayInfo] {
        let mainID = NSScreen.main.map(displayID(for:))
        return NSScreen.screens.map { screen in
            let cgID = displayID(for: screen)
            let persistentID = persistentIdentifier(for: cgID)
            let frame = screen.frame
            return DisplayInfo(
                id: persistentID,
                displayID: cgID,
                name: screen.localizedName,
                width: Int(frame.width.rounded()),
                height: Int(frame.height.rounded()),
                isMain: cgID == mainID
            )
        }
    }

    @MainActor
    static func displayID(for screen: NSScreen) -> CGDirectDisplayID {
        (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
    }

    static func persistentIdentifier(for displayID: CGDirectDisplayID) -> String {
        if let uuidRef = CGDisplayCreateUUIDFromDisplayID(displayID)?.takeRetainedValue(),
           let cfStr = CFUUIDCreateString(nil, uuidRef) as String? {
            return cfStr
        }
        return "display-\(displayID)"
    }
}

import AppKit
import Carbon.HIToolbox
import Observation
import ServiceManagement
import SwiftUI

// MARK: - Domain Enums

enum AnnotationTool: String, CaseIterable, Identifiable, Sendable {
    case pen
    case laser
    case eraser
    case focus

    var id: String { rawValue }

    var title: String {
        switch self {
        case .pen: return "Pen"
        case .laser: return "Laser Pointer"
        case .eraser: return "Eraser"
        case .focus: return "Focus"
        }
    }

    var shortTitle: String {
        switch self {
        case .pen: return "Pen"
        case .laser: return "Laser"
        case .eraser: return "Eraser"
        case .focus: return "Focus"
        }
    }

    var symbolName: String {
        switch self {
        case .pen: return "pencil.tip"
        case .laser: return "laser.burst"
        case .eraser: return "eraser.fill"
        case .focus: return "circle.dashed.inset.filled"
        }
    }

    var shortcutBadge: String {
        switch self {
        case .pen: return "1"
        case .laser: return "2"
        case .eraser: return "3"
        case .focus: return "4"
        }
    }
}

enum BoardMode: String, CaseIterable, Identifiable, Sendable {
    case transparent
    case whiteboard
    case blackboard

    var id: String { rawValue }

    var title: String {
        switch self {
        case .transparent: return "Transparent"
        case .whiteboard: return "Whiteboard (Light)"
        case .blackboard: return "Blackboard (Dark)"
        }
    }

    var shortTitle: String {
        switch self {
        case .transparent: return "Screen"
        case .whiteboard: return "White"
        case .blackboard: return "Black"
        }
    }

    var symbolName: String {
        switch self {
        case .transparent: return "rectangle.dashed"
        case .whiteboard: return "rectangle.fill"
        case .blackboard: return "rectangle.inset.filled"
        }
    }

    var next: BoardMode {
        switch self {
        case .transparent: return .whiteboard
        case .whiteboard: return .blackboard
        case .blackboard: return .transparent
        }
    }

    var cgColor: CGColor {
        switch self {
        case .transparent:
            return CGColor(red: 0, green: 0, blue: 0, alpha: 0)
        case .whiteboard:
            return CGColor(red: 0.98, green: 0.98, blue: 0.985, alpha: 1.0)
        case .blackboard:
            return CGColor(red: 0.095, green: 0.10, blue: 0.115, alpha: 1.0)
        }
    }
}

enum PenColor: String, CaseIterable, Identifiable, Sendable {
    case red
    case amber
    case blue
    case green
    case purple
    case white
    case black

    var id: String { rawValue }

    var title: String {
        switch self {
        case .red: return "Crimson"
        case .amber: return "Amber"
        case .blue: return "Azure"
        case .green: return "Emerald"
        case .purple: return "Violet"
        case .white: return "White"
        case .black: return "Ink"
        }
    }

    var swiftUIColor: Color {
        Color(nsColor: nsColor)
    }

    var nsColor: NSColor {
        switch self {
        case .red: return NSColor(srgbRed: 1.0, green: 0.23, blue: 0.28, alpha: 1.0)
        case .amber: return NSColor(srgbRed: 1.0, green: 0.72, blue: 0.06, alpha: 1.0)
        case .blue: return NSColor(srgbRed: 0.14, green: 0.56, blue: 1.0, alpha: 1.0)
        case .green: return NSColor(srgbRed: 0.16, green: 0.80, blue: 0.44, alpha: 1.0)
        case .purple: return NSColor(srgbRed: 0.69, green: 0.36, blue: 1.0, alpha: 1.0)
        case .white: return NSColor(srgbRed: 0.98, green: 0.98, blue: 0.99, alpha: 1.0)
        case .black: return NSColor(srgbRed: 0.11, green: 0.11, blue: 0.13, alpha: 1.0)
        }
    }

    var cgColor: CGColor {
        nsColor.cgColor
    }
}

enum PenWidth: String, CaseIterable, Identifiable, Sendable {
    case thin
    case medium
    case thick

    var id: String { rawValue }

    var title: String {
        switch self {
        case .thin: return "Fine"
        case .medium: return "Medium"
        case .thick: return "Bold"
        }
    }

    var shortLabel: String {
        switch self {
        case .thin: return "S"
        case .medium: return "M"
        case .thick: return "L"
        }
    }

    var points: CGFloat {
        switch self {
        case .thin: return 3.0
        case .medium: return 5.5
        case .thick: return 9.5
        }
    }
}

enum LaserColor: String, CaseIterable, Identifiable, Sendable {
    case red
    case cyan
    case lime
    case amber

    var id: String { rawValue }

    var title: String {
        switch self {
        case .red: return "Ruby Red"
        case .cyan: return "Electric Cyan"
        case .lime: return "Neon Lime"
        case .amber: return "Solar Amber"
        }
    }

    var nsColor: NSColor {
        switch self {
        case .red: return NSColor(srgbRed: 1.0, green: 0.15, blue: 0.22, alpha: 1.0)
        case .cyan: return NSColor(srgbRed: 0.05, green: 0.84, blue: 1.0, alpha: 1.0)
        case .lime: return NSColor(srgbRed: 0.22, green: 0.96, blue: 0.38, alpha: 1.0)
        case .amber: return NSColor(srgbRed: 1.0, green: 0.72, blue: 0.08, alpha: 1.0)
        }
    }

    var swiftUIColor: Color { Color(nsColor: nsColor) }
    var cgColor: CGColor { nsColor.cgColor }
}

// MARK: - Global Hotkey Model

struct HotkeyShortcut: Codable, Equatable, Sendable {
    var keyCode: UInt32
    var carbonModifiers: UInt32

    static let defaultToggle = HotkeyShortcut(
        keyCode: UInt32(kVK_ANSI_A),
        carbonModifiers: UInt32(cmdKey | shiftKey)
    )

    var displayString: String {
        var parts = ""
        if carbonModifiers & UInt32(controlKey) != 0 { parts += "⌃" }
        if carbonModifiers & UInt32(optionKey) != 0 { parts += "⌥" }
        if carbonModifiers & UInt32(shiftKey) != 0 { parts += "⇧" }
        if carbonModifiers & UInt32(cmdKey) != 0 { parts += "⌘" }
        parts += Self.keyLabel(for: keyCode)
        return parts
    }

    static func carbonModifiers(from flags: NSEvent.ModifierFlags) -> UInt32 {
        var result: UInt32 = 0
        if flags.contains(.command) { result |= UInt32(cmdKey) }
        if flags.contains(.shift) { result |= UInt32(shiftKey) }
        if flags.contains(.option) { result |= UInt32(optionKey) }
        if flags.contains(.control) { result |= UInt32(controlKey) }
        return result
    }

    static func keyLabel(for keyCode: UInt32) -> String {
        switch Int(keyCode) {
        case kVK_ANSI_A: return "A"
        case kVK_ANSI_B: return "B"
        case kVK_ANSI_C: return "C"
        case kVK_ANSI_D: return "D"
        case kVK_ANSI_E: return "E"
        case kVK_ANSI_F: return "F"
        case kVK_ANSI_G: return "G"
        case kVK_ANSI_H: return "H"
        case kVK_ANSI_I: return "I"
        case kVK_ANSI_J: return "J"
        case kVK_ANSI_K: return "K"
        case kVK_ANSI_L: return "L"
        case kVK_ANSI_M: return "M"
        case kVK_ANSI_N: return "N"
        case kVK_ANSI_O: return "O"
        case kVK_ANSI_P: return "P"
        case kVK_ANSI_Q: return "Q"
        case kVK_ANSI_R: return "R"
        case kVK_ANSI_S: return "S"
        case kVK_ANSI_T: return "T"
        case kVK_ANSI_U: return "U"
        case kVK_ANSI_V: return "V"
        case kVK_ANSI_W: return "W"
        case kVK_ANSI_X: return "X"
        case kVK_ANSI_Y: return "Y"
        case kVK_ANSI_Z: return "Z"
        case kVK_ANSI_0: return "0"
        case kVK_ANSI_1: return "1"
        case kVK_ANSI_2: return "2"
        case kVK_ANSI_3: return "3"
        case kVK_ANSI_4: return "4"
        case kVK_ANSI_5: return "5"
        case kVK_ANSI_6: return "6"
        case kVK_ANSI_7: return "7"
        case kVK_ANSI_8: return "8"
        case kVK_ANSI_9: return "9"
        case kVK_Space: return "Space"
        case kVK_F1: return "F1"
        case kVK_F2: return "F2"
        case kVK_F3: return "F3"
        case kVK_F4: return "F4"
        case kVK_F5: return "F5"
        case kVK_F6: return "F6"
        case kVK_F7: return "F7"
        case kVK_F8: return "F8"
        case kVK_F9: return "F9"
        case kVK_F10: return "F10"
        case kVK_F11: return "F11"
        case kVK_F12: return "F12"
        default: return "Key(\(keyCode))"
        }
    }
}

// MARK: - SessionState

@MainActor
@Observable
final class SessionState {
    private enum DefaultsKey {
        static let penColor = "penColor"
        static let penWidth = "penWidth"
        static let laserColor = "laserColor"
        static let laserFadeDuration = "laserFadeDuration"
        static let focusRadius = "focusRadius"
        static let focusDimOpacity = "focusDimOpacity"
        static let autoClearOnHide = "autoClearOnHide"
        static let defaultBoardStyle = "defaultBoardStyle"
        static let globalHotkey = "globalHotkey"
    }

    private let defaults: UserDefaults

    // Live overlay state
    var isOverlayVisible: Bool = false
    var isPassThrough: Bool = false
    var activeTool: AnnotationTool = .pen
    var boardMode: BoardMode = .transparent
    var canUndo: Bool = false
    var canRedo: Bool = false
    var hasStrokes: Bool = false

    // Persisted preferences
    var penColor: PenColor {
        didSet { defaults.set(penColor.rawValue, forKey: DefaultsKey.penColor) }
    }

    var penWidth: PenWidth {
        didSet { defaults.set(penWidth.rawValue, forKey: DefaultsKey.penWidth) }
    }

    var laserColor: LaserColor {
        didSet {
            defaults.set(laserColor.rawValue, forKey: DefaultsKey.laserColor)
            onVisualConfigChanged?()
        }
    }

    var laserFadeDuration: Double {
        didSet {
            let clamped = min(max(laserFadeDuration, 0.35), 2.5)
            if clamped != laserFadeDuration { laserFadeDuration = clamped; return }
            defaults.set(laserFadeDuration, forKey: DefaultsKey.laserFadeDuration)
            onVisualConfigChanged?()
        }
    }

    var focusRadius: CGFloat {
        didSet {
            let clamped = min(max(focusRadius, 56), 420)
            if clamped != focusRadius { focusRadius = clamped; return }
            defaults.set(Double(focusRadius), forKey: DefaultsKey.focusRadius)
            onVisualConfigChanged?()
        }
    }

    var focusDimOpacity: Double {
        didSet {
            let clamped = min(max(focusDimOpacity, 0.20), 0.90)
            if clamped != focusDimOpacity { focusDimOpacity = clamped; return }
            defaults.set(focusDimOpacity, forKey: DefaultsKey.focusDimOpacity)
            onVisualConfigChanged?()
        }
    }

    var autoClearOnHide: Bool {
        didSet { defaults.set(autoClearOnHide, forKey: DefaultsKey.autoClearOnHide) }
    }

    /// Preferred board backdrop when toggling Board Mode on from transparent (light whiteboard or dark blackboard).
    var preferredBoardStyle: BoardMode {
        didSet {
            let normalized: BoardMode = (preferredBoardStyle == .blackboard) ? .blackboard : .whiteboard
            if normalized != preferredBoardStyle { preferredBoardStyle = normalized; return }
            defaults.set(preferredBoardStyle.rawValue, forKey: DefaultsKey.defaultBoardStyle)
        }
    }

    var globalHotkey: HotkeyShortcut {
        didSet {
            if let data = try? JSONEncoder().encode(globalHotkey) {
                defaults.set(data, forKey: DefaultsKey.globalHotkey)
            }
            onHotkeyChanged?(globalHotkey)
        }
    }

    var launchAtLogin: Bool {
        get { SMAppService.mainApp.status == .enabled }
        set {
            do {
                if newValue {
                    try SMAppService.mainApp.register()
                } else {
                    try SMAppService.mainApp.unregister()
                }
            } catch {
                // Non-fatal in unsigned/local debug builds; ignore quietly.
            }
        }
    }

    // Coordinator hooks (set by OverlayWindowManager)
    @ObservationIgnored var onToggleOverlay: (() -> Void)?
    @ObservationIgnored var onShowOverlay: (() -> Void)?
    @ObservationIgnored var onHideOverlay: (() -> Void)?
    @ObservationIgnored var onClearCanvas: (() -> Void)?
    @ObservationIgnored var onUndo: (() -> Void)?
    @ObservationIgnored var onRedo: (() -> Void)?
    @ObservationIgnored var onPassThroughChanged: (() -> Void)?
    @ObservationIgnored var onToolOrBoardChanged: (() -> Void)?
    @ObservationIgnored var onVisualConfigChanged: (() -> Void)?
    @ObservationIgnored var onHotkeyChanged: ((HotkeyShortcut) -> Void)?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.penColor = defaults.string(forKey: DefaultsKey.penColor).flatMap(PenColor.init(rawValue:)) ?? .red
        self.penWidth = defaults.string(forKey: DefaultsKey.penWidth).flatMap(PenWidth.init(rawValue:)) ?? .medium
        self.laserColor = defaults.string(forKey: DefaultsKey.laserColor).flatMap(LaserColor.init(rawValue:)) ?? .red
        let savedFade = defaults.double(forKey: DefaultsKey.laserFadeDuration)
        self.laserFadeDuration = savedFade > 0 ? min(max(savedFade, 0.35), 2.5) : 0.95
        let savedRadius = defaults.double(forKey: DefaultsKey.focusRadius)
        self.focusRadius = savedRadius > 0 ? CGFloat(min(max(savedRadius, 56), 420)) : 135
        let savedDim = defaults.double(forKey: DefaultsKey.focusDimOpacity)
        self.focusDimOpacity = savedDim > 0 ? min(max(savedDim, 0.20), 0.90) : 0.62
        self.autoClearOnHide = defaults.bool(forKey: DefaultsKey.autoClearOnHide)
        let savedBoard = defaults.string(forKey: DefaultsKey.defaultBoardStyle).flatMap(BoardMode.init(rawValue:))
        self.preferredBoardStyle = (savedBoard == .blackboard) ? .blackboard : .whiteboard

        if let data = defaults.data(forKey: DefaultsKey.globalHotkey),
           let decoded = try? JSONDecoder().decode(HotkeyShortcut.self, from: data) {
            self.globalHotkey = decoded
        } else {
            self.globalHotkey = .defaultToggle
        }
    }

    // MARK: - Actions

    func toggleOverlay() {
        onToggleOverlay?()
    }

    func showOverlay() {
        onShowOverlay?()
    }

    func hideOverlay() {
        onHideOverlay?()
    }

    func selectTool(_ tool: AnnotationTool, ensureVisible: Bool = false) {
        activeTool = tool
        if isPassThrough {
            isPassThrough = false
            onPassThroughChanged?()
        }
        if ensureVisible && !isOverlayVisible {
            onShowOverlay?()
        } else {
            onToolOrBoardChanged?()
        }
    }

    func setBoardMode(_ mode: BoardMode, ensureVisible: Bool = false) {
        boardMode = mode
        if mode != .transparent {
            preferredBoardStyle = mode
            // Ensure pen stays readable when switching directly to a light/dark board
            if mode == .whiteboard && penColor == .white {
                penColor = .black
            } else if mode == .blackboard && penColor == .black {
                penColor = .white
            }
        }
        if ensureVisible && !isOverlayVisible {
            onShowOverlay?()
        } else {
            onToolOrBoardChanged?()
        }
    }

    func cycleBoardMode() {
        setBoardMode(boardMode.next)
    }

    func toggleBoardMode() {
        if boardMode == .transparent {
            setBoardMode(preferredBoardStyle)
        } else {
            setBoardMode(.transparent)
        }
    }

    func togglePassThrough() {
        isPassThrough.toggle()
        onPassThroughChanged?()
    }

    func clearCanvas() {
        onClearCanvas?()
    }

    func undo() {
        onUndo?()
    }

    func redo() {
        onRedo?()
    }

    func adjustFocusRadius(by delta: CGFloat) {
        focusRadius = min(max(focusRadius + delta, 56), 420)
    }
}

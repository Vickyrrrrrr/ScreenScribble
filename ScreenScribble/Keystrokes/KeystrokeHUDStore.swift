import Foundation
import Observation

struct KeystrokeEntry: Identifiable, Equatable, Sendable {
    let id: UUID
    let label: String
    var repeatCount: Int
    var updatedAt: Date

    init(id: UUID = UUID(), label: String, repeatCount: Int = 1, updatedAt: Date = Date()) {
        self.id = id
        self.label = label
        self.repeatCount = repeatCount
        self.updatedAt = updatedAt
    }

    var displayText: String {
        repeatCount > 1 ? "\(label) ×\(repeatCount)" : label
    }
}

/// Event-driven store for visible keystroke pills with per-entry async expiry tasks (zero polling timers).
@MainActor
@Observable
final class KeystrokeHUDStore {
    private(set) var entries: [KeystrokeEntry] = []

    @ObservationIgnored private var expiryTasks: [UUID: Task<Void, Never>] = [:]
    @ObservationIgnored var onEntriesChanged: (() -> Void)?

    func record(
        label: String,
        style: KeystrokeVisualStyle,
        maxCount: Int,
        duration: Double,
        now: Date = Date(),
        scheduleExpiry: Bool = true
    ) {
        let clampedLimit = (style == .singlePill) ? 1 : min(max(maxCount, 1), 10)
        let clampedDuration = min(max(duration, 0.5), 5.0)

        // Collapse rapid repeated presses of the exact same key into "key ×N"
        if var last = entries.last,
           last.label == label,
           now.timeIntervalSince(last.updatedAt) <= 0.75 {
            last.repeatCount += 1
            last.updatedAt = now
            entries[entries.count - 1] = last
            if scheduleExpiry {
                scheduleRemoval(for: last.id, after: clampedDuration)
            }
            onEntriesChanged?()
            return
        }

        let entry = KeystrokeEntry(label: label, repeatCount: 1, updatedAt: now)
        if style == .singlePill {
            cancelAllExpiryTasks()
            entries = [entry]
        } else {
            entries.append(entry)
            if entries.count > clampedLimit {
                let overflow = entries.count - clampedLimit
                for removed in entries.prefix(overflow) {
                    expiryTasks.removeValue(forKey: removed.id)?.cancel()
                }
                entries.removeFirst(overflow)
            }
        }

        if scheduleExpiry {
            scheduleRemoval(for: entry.id, after: clampedDuration)
        }
        onEntriesChanged?()
    }

    func applyLimit(style: KeystrokeVisualStyle, maxCount: Int) {
        let clampedLimit = (style == .singlePill) ? 1 : min(max(maxCount, 1), 10)
        guard entries.count > clampedLimit else { return }
        let overflow = entries.count - clampedLimit
        for removed in entries.prefix(overflow) {
            expiryTasks.removeValue(forKey: removed.id)?.cancel()
        }
        entries.removeFirst(overflow)
        onEntriesChanged?()
    }

    func clear() {
        cancelAllExpiryTasks()
        guard !entries.isEmpty else { return }
        entries.removeAll()
        onEntriesChanged?()
    }

    private func scheduleRemoval(for id: UUID, after duration: Double) {
        expiryTasks.removeValue(forKey: id)?.cancel()
        expiryTasks[id] = Task { [weak self] in
            try? await Task.sleep(for: .seconds(duration))
            guard !Task.isCancelled else { return }
            self?.removeEntry(id: id)
        }
    }

    private func removeEntry(id: UUID) {
        expiryTasks.removeValue(forKey: id)
        if let idx = entries.firstIndex(where: { $0.id == id }) {
            entries.remove(at: idx)
            onEntriesChanged?()
        }
    }

    private func cancelAllExpiryTasks() {
        for task in expiryTasks.values {
            task.cancel()
        }
        expiryTasks.removeAll()
    }
}

import Foundation

final class FrameRing<T> {
    private struct Slot {
        let id: Int64
        let codeValues: Set<String>
        let createdAtMs: Int64
        var frame: T
    }

    static var overwriteWindowMs: Int64 { 500 }

    private var capacity: Int
    private let nowMs: () -> Int64
    private var slots: [Slot] = []
    private let lock = NSLock()

    private var nextId: Int64 = 1

    private var _generation: Int64 = 0

    init(
        capacity: Int,
        nowMs: @escaping () -> Int64 = { Int64(ProcessInfo.processInfo.systemUptime * 1000) }
    ) {
        self.capacity = capacity
        self.nowMs = nowMs
    }

    var generation: Int64 {
        lock.lock()
        defer { lock.unlock() }
        return _generation
    }

    func put(codeValues: Set<String>, frame: T) -> Int64 {
        lock.lock()
        defer { lock.unlock() }
        return putLocked(codeValues: codeValues, frame: frame)
    }

    func put(codeValues: Set<String>, frame: T, generation: Int64) -> Int64? {
        lock.lock()
        defer { lock.unlock() }
        guard generation == _generation else { return nil }
        return putLocked(codeValues: codeValues, frame: frame)
    }

    func get(_ id: Int64) -> T? {
        lock.lock()
        defer { lock.unlock() }
        return slots.first { $0.id == id }?.frame
    }

    func resize(capacity: Int) {
        lock.lock()
        defer { lock.unlock() }
        self.capacity = capacity
        if slots.count > capacity {
            slots.removeFirst(slots.count - capacity)
        }
    }

    func clear() {
        lock.lock()
        defer { lock.unlock() }
        slots.removeAll()
        _generation += 1
    }

    private func putLocked(codeValues: Set<String>, frame: T) -> Int64 {
        let now = nowMs()
        if let newestIndex = slots.indices.last,
           slots[newestIndex].codeValues == codeValues,
           now - slots[newestIndex].createdAtMs <= Self.overwriteWindowMs {
            slots[newestIndex].frame = frame
            return slots[newestIndex].id
        }
        if slots.count == capacity {
            slots.removeFirst()
        }
        let slot = Slot(id: nextId, codeValues: codeValues, createdAtMs: now, frame: frame)
        nextId += 1
        slots.append(slot)
        return slot.id
    }
}

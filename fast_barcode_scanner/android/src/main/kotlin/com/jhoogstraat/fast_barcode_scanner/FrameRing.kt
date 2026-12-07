package com.jhoogstraat.fast_barcode_scanner

class FrameRing<T>(
    capacity: Int,
    private val nowMs: () -> Long = { System.nanoTime() / 1_000_000 },
) {
    private class Slot<T>(
        val id: Long,
        val codeValues: Set<String>,
        val createdAtMs: Long,
        var frame: T,
    )

    private val slots = ArrayDeque<Slot<T>>()

    private var capacity = capacity

    private var nextId = 1L

    @get:Synchronized
    var generation = 0L
        private set

    @Synchronized
    fun put(codeValues: Set<String>, frame: T): Long {
        val now = nowMs()
        val newest = slots.lastOrNull()
        if (newest != null && newest.codeValues == codeValues &&
            now - newest.createdAtMs <= OVERWRITE_WINDOW_MS
        ) {
            newest.frame = frame
            return newest.id
        }
        if (slots.size == capacity) slots.removeFirst()
        val slot = Slot(nextId++, codeValues, now, frame)
        slots.addLast(slot)
        return slot.id
    }

    @Synchronized
    fun put(codeValues: Set<String>, frame: T, generation: Long): Long? =
        if (generation == this.generation) put(codeValues, frame) else null

    @Synchronized
    fun get(id: Long): T? = slots.firstOrNull { it.id == id }?.frame

    @Synchronized
    fun resize(capacity: Int) {
        require(capacity >= 1) { "Frame ring capacity must be at least 1, got $capacity" }
        this.capacity = capacity
        while (slots.size > capacity) slots.removeFirst()
    }

    @Synchronized
    fun clear() {
        slots.clear()
        generation++
    }

    companion object {
        const val OVERWRITE_WINDOW_MS = 500L
        const val DEFAULT_CAPACITY = 16
        const val MAX_CAPACITY = 32

        fun capacityFor(requested: Long?): Int =
            requested?.coerceIn(1L, MAX_CAPACITY.toLong())?.toInt() ?: DEFAULT_CAPACITY
    }
}

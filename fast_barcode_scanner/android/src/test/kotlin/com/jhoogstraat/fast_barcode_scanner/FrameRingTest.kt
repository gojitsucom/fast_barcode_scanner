package com.jhoogstraat.fast_barcode_scanner

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Test

class FrameRingTest {

    @Test
    fun `new code set takes a new id`() {
        val ring = FrameRing<String>(16)

        val first = ring.put(setOf("a"), "f1")
        val second = ring.put(setOf("b"), "f2")

        assertNotEquals(first, second)
        assertEquals("f1", ring.get(first))
        assertEquals("f2", ring.get(second))
    }

    @Test
    fun `equal code set overwrites newest slot and keeps its id`() {
        val ring = FrameRing<String>(16)

        val first = ring.put(setOf("a"), "f1")
        val second = ring.put(setOf("a"), "f2")

        assertEquals(first, second)
        assertEquals("f2", ring.get(first))
    }

    @Test
    fun `equal set within 500 ms overwrites and keeps id`() {
        var nowMs = 1_000L
        val ring = FrameRing<String>(16) { nowMs }

        val first = ring.put(setOf("a"), "f1")
        nowMs += 500
        val second = ring.put(setOf("a"), "f2")

        assertEquals(first, second)
        assertEquals("f2", ring.get(first))
    }

    @Test
    fun `equal set after 500 ms takes new id and old id still resolves`() {
        var nowMs = 1_000L
        val ring = FrameRing<String>(16) { nowMs }

        val first = ring.put(setOf("a"), "f1")
        nowMs += 501
        val second = ring.put(setOf("a"), "f2")

        assertNotEquals(first, second)
        assertEquals("f1", ring.get(first))
        assertEquals("f2", ring.get(second))
    }

    @Test
    fun `seventeenth distinct set evicts the oldest`() {
        val ring = FrameRing<String>(16)

        val ids = (0 until 17).map { ring.put(setOf("code$it"), "f$it") }

        assertNull(ring.get(ids.first()))
        ids.drop(1).forEach { assertNotNull(ring.get(it)) }
    }

    @Test
    fun `clear empties the ring`() {
        val ring = FrameRing<String>(16)
        val id = ring.put(setOf("a"), "f1")

        ring.clear()

        assertNull(ring.get(id))
    }

    @Test
    fun `put from before clear is dropped`() {
        val ring = FrameRing<String>(16)
        val generation = ring.generation

        ring.clear()
        val id = ring.put(setOf("a"), "f1", generation)

        assertNull(id)
        assertNull(ring.get(1L))
    }

    @Test
    fun `put from current generation is kept`() {
        val ring = FrameRing<String>(16)
        ring.clear()

        val id = ring.put(setOf("a"), "f1", ring.generation)

        assertEquals("f1", ring.get(id!!))
    }

    @Test
    fun `resize keeps newest frames and later ids keep counting up`() {
        val ring = FrameRing<String>(4)
        val ids = listOf("a", "b", "c").map { ring.put(setOf(it), "f$it") }

        ring.resize(2)
        val next = ring.put(setOf("d"), "fd")

        assertNull(ring.get(ids[0]))
        assertNull(ring.get(ids[1]))
        assertEquals("fc", ring.get(ids[2]))
        assertEquals("fd", ring.get(next))
        assertEquals(ids[2] + 1, next)
    }

    @Test(expected = IllegalArgumentException::class)
    fun `resize below 1 throws`() {
        FrameRing<String>(4).resize(0)
    }

    @Test
    fun `capacityFor maps null to default and clamps to 1 until 32`() {
        assertEquals(16, FrameRing.capacityFor(null))
        assertEquals(4, FrameRing.capacityFor(4))
        assertEquals(1, FrameRing.capacityFor(0))
        assertEquals(1, FrameRing.capacityFor(-5))
        assertEquals(32, FrameRing.capacityFor(33))
        assertEquals(32, FrameRing.capacityFor(4_294_967_297))
    }
}

//
//  RingBufferTests.swift
//  MonitorKitTests
//

import Foundation
import Testing
@testable import MonitorKit

@Suite("RingBuffer")
struct RingBufferTests {

    @Test("Appends below capacity preserve order")
    func belowCapacity() {
        var buffer = RingBuffer<Int>(capacity: 5)
        buffer.append(1)
        buffer.append(2)
        buffer.append(3)

        #expect(buffer.elements == [1, 2, 3])
        #expect(buffer.count == 3)
        #expect(buffer.last == 3)
        #expect(!buffer.isEmpty)
    }

    @Test("Appending beyond capacity evicts the oldest, keeps order")
    func overwrite() {
        var buffer = RingBuffer<Int>(capacity: 3)
        for value in 1...5 { buffer.append(value) }

        #expect(buffer.elements == [3, 4, 5])
        #expect(buffer.count == 3)
        #expect(buffer.last == 5)
    }

    @Test("Wraps correctly across many revolutions")
    func manyRevolutions() {
        var buffer = RingBuffer<Int>(capacity: 4)
        for value in 1...103 { buffer.append(value) }

        #expect(buffer.elements == [100, 101, 102, 103])
        #expect(buffer.last == 103)
    }

    @Test("Empty buffer behaves")
    func empty() {
        let buffer = RingBuffer<Double>(capacity: 8)
        #expect(buffer.isEmpty)
        #expect(buffer.elements.isEmpty)
        #expect(buffer.last == nil)
    }

    @Test("Shrinking capacity keeps the most recent elements")
    func shrink() {
        var buffer = RingBuffer<Int>(capacity: 5)
        for value in 1...5 { buffer.append(value) }

        buffer.setCapacity(2)
        #expect(buffer.capacity == 2)
        #expect(buffer.elements == [4, 5])

        // Appends after resizing still behave.
        buffer.append(6)
        #expect(buffer.elements == [5, 6])
    }

    @Test("Growing capacity preserves contents and allows more")
    func grow() {
        var buffer = RingBuffer<Int>(capacity: 2)
        buffer.append(1)
        buffer.append(2)
        buffer.append(3) // evicts 1

        buffer.setCapacity(4)
        #expect(buffer.elements == [2, 3])

        buffer.append(4)
        buffer.append(5)
        #expect(buffer.elements == [2, 3, 4, 5])
        buffer.append(6)
        #expect(buffer.elements == [3, 4, 5, 6])
    }

    @Test("Capacity is clamped to at least 1")
    func capacityClamp() {
        var buffer = RingBuffer<Int>(capacity: 0)
        #expect(buffer.capacity == 1)
        buffer.append(1)
        buffer.append(2)
        #expect(buffer.elements == [2])
    }

    @Test("removeAll empties but keeps capacity")
    func removeAll() {
        var buffer = RingBuffer<Int>(capacity: 3)
        for value in 1...5 { buffer.append(value) }

        buffer.removeAll()
        #expect(buffer.isEmpty)
        #expect(buffer.capacity == 3)

        buffer.append(9)
        #expect(buffer.elements == [9])
    }
}

@Suite("HistoryStore")
struct HistoryStoreTests {

    private func snapshot(
        cpu: Double? = nil,
        gpu: Double? = nil,
        memoryFraction: Double? = nil,
        download: Double? = nil
    ) -> SystemSnapshot {
        var result = SystemSnapshot(timestamp: Date())
        if let cpu {
            result.cpu = CPUSnapshot(
                timestamp: Date(), totalUsage: cpu, perCoreUsage: [cpu],
                userFraction: cpu, systemFraction: 0, idleFraction: 1 - cpu
            )
        }
        if let gpu {
            result.gpu = GPUSnapshot(timestamp: Date(), name: "Test GPU", utilization: gpu)
        }
        if let memoryFraction {
            let total: UInt64 = 1_000
            result.memory = MemorySnapshot(
                timestamp: Date(), totalBytes: total,
                usedBytes: UInt64(memoryFraction * 1_000),
                appBytes: 0, wiredBytes: 0, compressedBytes: 0
            )
        }
        if let download {
            result.network = NetworkSnapshot(
                timestamp: Date(),
                downloadBytesPerSecond: download,
                uploadBytesPerSecond: download / 2
            )
        }
        return result
    }

    @Test("Appends each present section to its series")
    func appendAll() {
        var store = HistoryStore(capacity: 10)
        store.append(snapshot(cpu: 0.5, gpu: 0.7, memoryFraction: 0.8, download: 1_000))

        #expect(store.cpuUsage.elements == [0.5])
        #expect(store.gpuUtilization.elements == [0.7])
        #expect(store.memoryUsage.elements == [0.8])
        #expect(store.downloadRate.elements == [1_000])
        #expect(store.uploadRate.elements == [500])
    }

    @Test("Missing sections are skipped, not zero-filled")
    func partialSnapshot() {
        var store = HistoryStore(capacity: 10)
        store.append(snapshot(cpu: 0.5))          // first beat: CPU only
        store.append(snapshot(cpu: 0.6, gpu: 0.9))

        #expect(store.cpuUsage.elements == [0.5, 0.6])
        #expect(store.gpuUtilization.elements == [0.9])
        #expect(store.memoryUsage.isEmpty)
    }

    @Test("Rolls over at capacity")
    func rollover() {
        var store = HistoryStore(capacity: 2)
        store.append(snapshot(cpu: 0.1))
        store.append(snapshot(cpu: 0.2))
        store.append(snapshot(cpu: 0.3))

        #expect(store.cpuUsage.elements == [0.2, 0.3])
    }

    @Test("setCapacity applies to every series")
    func capacityChange() {
        var store = HistoryStore(capacity: 5)
        for index in 1...5 {
            store.append(snapshot(cpu: Double(index) / 10, gpu: Double(index) / 10))
        }

        store.setCapacity(2)
        #expect(store.cpuUsage.elements == [0.4, 0.5])
        #expect(store.gpuUtilization.elements == [0.4, 0.5])
        #expect(store.cpuUsage.capacity == 2)
    }
}

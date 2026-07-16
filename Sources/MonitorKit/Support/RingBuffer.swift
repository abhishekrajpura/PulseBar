//
//  RingBuffer.swift
//  MonitorKit
//
//  Fixed-capacity circular buffer for metric history.
//
//  Performance characteristics (why not just Array + removeFirst):
//    - append is O(1) with zero allocation once the buffer is full — the
//      steady state for an app that appends one sample per second, forever.
//    - `removeFirst` on Array is O(n) and shifts memory every tick.
//
//  Value type on purpose: snapshots of history can be handed to the UI
//  with copy semantics and no shared mutable state.
//

import Foundation

/// A fixed-capacity FIFO ring. Appending beyond capacity overwrites the
/// oldest element.
public struct RingBuffer<Element: Sendable>: Sendable {

    /// Backing storage; grows to `capacity` then stays put.
    private var storage: [Element]

    /// Monotonic count of appends; `writeIndex % capacity` is the next slot
    /// to overwrite once the buffer is full.
    private var writeIndex = 0

    /// Maximum number of retained elements.
    public private(set) var capacity: Int

    /// Creates an empty buffer.
    /// - Parameter capacity: Must be at least 1 (clamped).
    public init(capacity: Int) {
        self.capacity = max(1, capacity)
        self.storage = []
        self.storage.reserveCapacity(self.capacity)
    }

    /// Number of elements currently held (≤ capacity).
    public var count: Int { storage.count }

    public var isEmpty: Bool { storage.isEmpty }

    /// The most recently appended element.
    public var last: Element? {
        guard !storage.isEmpty else { return nil }
        if storage.count < capacity { return storage[storage.count - 1] }
        return storage[(writeIndex - 1) % capacity]
    }

    /// Elements in append order (oldest first). O(count), allocates —
    /// intended for render passes, not hot loops.
    public var elements: [Element] {
        if storage.count < capacity { return storage }
        let split = writeIndex % capacity
        return Array(storage[split...]) + Array(storage[..<split])
    }

    /// Appends an element, evicting the oldest when full.
    public mutating func append(_ element: Element) {
        if storage.count < capacity {
            storage.append(element)
        } else {
            storage[writeIndex % capacity] = element
        }
        writeIndex += 1
    }

    /// Changes the capacity, keeping the most recent elements when
    /// shrinking. Resets internal indices; O(count).
    public mutating func setCapacity(_ newCapacity: Int) {
        let clamped = max(1, newCapacity)
        guard clamped != capacity else { return }

        let recent = Array(elements.suffix(clamped))
        capacity = clamped
        storage = recent
        storage.reserveCapacity(clamped)
        writeIndex = recent.count
    }

    /// Removes all elements, keeping the capacity.
    public mutating func removeAll() {
        storage.removeAll(keepingCapacity: true)
        writeIndex = 0
    }
}

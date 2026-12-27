import AppKit
import os
import PrivateApi

/// Distances are fractions of the trackpad. Decide on lift, not when crossing
/// the threshold: a fourth finger may still join a three-finger gesture.
struct ThreeFingerSwipe {
    private var start: CGPoint?
    private var last = CGPoint.zero
    private var began = 0.0
    private var previous = 0.0
    private var blocked = false

    mutating func push(count: Int, x: Double, y: Double, time: Double) -> CGFloat? {
        if time < previous || time - previous > 0.3 { self = Self() }
        previous = time
        if count > 3 { blocked = true }
        if count < 3 {
            defer {
                if count == 0 { self = Self() }
                else if start != nil { blocked = true }
            }
            guard !blocked, let start, time - began <= 1.2 else { return nil }
            let dx = last.x - start.x, dy = last.y - start.y
            return abs(dx) >= 0.10 && abs(dx) > abs(dy) * 1.2 ? dx : nil
        }
        guard !blocked else { return nil }
        last = CGPoint(x: x, y: y)
        if let start {
            if abs(last.y - start.y) > 0.12 && abs(last.y - start.y) > abs(last.x - start.x) { blocked = true }
        } else {
            start = last
            began = time
        }
        return nil
    }
}

/// The contact callback runs on a device thread. Only completed gestures reach
/// the main actor. No touch data is stored after lift or written to disk.
private let swipes = OSAllocatedUnfairLock(initialState: [UInt: ThreeFingerSwipe]())

private func handleFrame(_ device: UInt, _ count: Int32, _ x: Double, _ y: Double, _ time: Double) {
    let delta = swipes.withLock { trackers -> CGFloat? in
        if count < 3 && trackers[device] == nil { return nil }
        let result = trackers[device, default: ThreeFingerSwipe()].push(count: Int(count), x: x, y: y, time: time)
        if count == 0 { trackers[device] = nil }
        return result
    }
    if let delta {
        Task { @MainActor in
            guard !NSEvent.modifierFlags.contains(.control) else { return }
            WorkspaceSwipe.shared.switchWorkspace(dx: delta, dy: 0)
        }
    }
}

@MainActor enum TrackpadContacts {
    static func start() -> Bool { SagradaStartTrackpad(handleFrame) }
    static func stop() {
        SagradaStopTrackpad()
        swipes.withLock { $0.removeAll() }
    }
}

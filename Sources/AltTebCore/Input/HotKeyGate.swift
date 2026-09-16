import Foundation

enum HotKeyGate {
    enum TriggerSource { case tap, hotKey }

    /// 같은 입구의 연타는 보존하고, 다른 경로로 근접해 도착한 같은 누름만 억제한다.
    static let duplicateWindow: TimeInterval = 0.05

    static func shouldAccept(
        _ source: TriggerSource,
        now: Date,
        lastTapTriggerAt: Date?,
        lastHotKeyTriggerAt: Date?,
        window: TimeInterval = duplicateWindow
    ) -> Bool {
        let other = source == .tap ? lastHotKeyTriggerAt : lastTapTriggerAt
        guard let other else { return true }
        let elapsed = now.timeIntervalSince(other)
        return elapsed < 0 || elapsed >= window
    }
}

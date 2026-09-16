import Foundation

enum EventTapHealth {
    /// 순간 지연으로 탭을 갈아 끼우지 않도록 불일치가 지속되는 시간을 잰다.
    static let deafMargin: TimeInterval = 10
    /// 시스템 입력 조회는 가벼우며, 이 간격이면 최초 감지까지 최대 약 15초다.
    static let healthCheckInterval: TimeInterval = 5
    /// 두 경과 시간을 읽는 순간의 차이를 입력 누락으로 오해하지 않는다.
    static let mismatchTolerance: TimeInterval = 0.05
    /// 회차 취소는 사용자에게 보이므로 한 번 더 확인한다.
    static let deafChecksBeforeClosingSession = 2
    /// 복구되지 않는 탭을 계속 갈아 끼우지 않도록 최대 5분까지 물러난다.
    static let recoveryBackoffCeiling: TimeInterval = 300
    private static let recoveryBackoffMultiplier: TimeInterval = 2

    static func evaluate(
        now: Date,
        secondsSinceSystemInput: Double,
        secondsSinceOurCallback: Double,
        mismatchSince: Date?,
        margin: Double = deafMargin
    ) -> (isDeaf: Bool, mismatchSince: Date?) {
        guard secondsSinceSystemInput.isFinite, secondsSinceOurCallback.isFinite,
              secondsSinceSystemInput >= 0, secondsSinceOurCallback >= 0,
              secondsSinceOurCallback > secondsSinceSystemInput + mismatchTolerance
        else { return (false, nil) }

        // 경과 시간의 차이는 입력이 멎으면 고정되므로 문턱과 비교할 수 없다.
        let since = min(mismatchSince ?? now, now)
        return (now.timeIntervalSince(since) >= margin, since)
    }

    /// 회차 보호와 재시도 정책도 시스템 없이 같은 시간축에서 확인하기 위한 값 상태다.
    struct RecoveryState {
        private(set) var mismatchSince: Date?
        private(set) var consecutiveDeafChecks = 0
        private(set) var recoveryDelay: TimeInterval = 0
        private(set) var nextRecoveryAt: Date?
        private(set) var recoveryAttempts = 0

        mutating func observe(
            now: Date,
            secondsSinceSystemInput: Double,
            secondsSinceOurCallback: Double,
            isSecureInput: Bool
        ) -> Int {
            guard !isSecureInput else {
                clearMismatch()
                return 0
            }
            let result = EventTapHealth.evaluate(
                now: now, secondsSinceSystemInput: secondsSinceSystemInput,
                secondsSinceOurCallback: secondsSinceOurCallback, mismatchSince: mismatchSince
            )
            mismatchSince = result.mismatchSince
            guard result.isDeaf else {
                consecutiveDeafChecks = 0
                return 0
            }
            consecutiveDeafChecks = min(consecutiveDeafChecks + 1, deafChecksBeforeClosingSession)
            guard nextRecoveryAt.map({ now >= $0 }) ?? true else { return 0 }
            return consecutiveDeafChecks
        }

        mutating func clearMismatch() {
            mismatchSince = nil
            consecutiveDeafChecks = 0
        }

        mutating func didAttemptRecovery(at now: Date) {
            recoveryAttempts += 1
            recoveryDelay = min(
                max(healthCheckInterval, recoveryDelay * recoveryBackoffMultiplier),
                recoveryBackoffCeiling
            )
            nextRecoveryAt = now.addingTimeInterval(recoveryDelay)
            consecutiveDeafChecks = 0
        }

        mutating func receivedCallback() {
            self = Self()
        }
    }
}

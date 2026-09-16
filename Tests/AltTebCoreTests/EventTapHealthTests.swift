import Foundation
import Testing

@testable import AltTebCore

@Suite("이벤트 탭 건강 판정")
struct EventTapHealthTests {
    private let origin = Date(timeIntervalSinceReferenceDate: 0)

    @Test("입력과 콜백이 같거나 콜백이 더 최근이면 정상이다")
    func healthyCallbacks() {
        for (system, callback) in [(1.0, 1.0), (300, 300), (300, 60)] {
            let result = EventTapHealth.evaluate(now: origin, secondsSinceSystemInput: system,
                secondsSinceOurCallback: callback, mismatchSince: nil)
            #expect(!result.isDeaf)
            #expect(result.mismatchSince == nil)
        }
    }

    @Test("불일치가 12초 지속되면 귀먹음이다")
    func persistentMismatch() {
        let result = EventTapHealth.evaluate(now: origin.addingTimeInterval(12),
            secondsSinceSystemInput: 1, secondsSinceOurCallback: 60, mismatchSince: origin)
        #expect(result.isDeaf)
    }

    @Test("불일치가 있어도 유예 중에는 복구하지 않는다")
    func toleratesTemporaryDelay() {
        let result = EventTapHealth.evaluate(now: origin.addingTimeInterval(3),
            secondsSinceSystemInput: 1, secondsSinceOurCallback: 2, mismatchSince: origin)
        #expect(!result.isDeaf)
        #expect(result.mismatchSince == origin)
    }

    @Test("입력 1회 누락 뒤 무입력이어도 15초에 감지한다")
    func singleMissedInputThenSilence() {
        var since: Date?
        for time in [5.0, 10, 15, 600] {
            let result = EventTapHealth.evaluate(now: origin.addingTimeInterval(time),
                secondsSinceSystemInput: time - 1, secondsSinceOurCallback: time,
                mismatchSince: since)
            since = result.mismatchSince
            #expect(result.isDeaf == (time >= 15))
            #expect(since == origin.addingTimeInterval(5))
        }
    }

    @Test("콜백이 따라오면 불일치를 해제하고 다음 누락부터 다시 센다")
    func clearsMismatchWhenCallbackArrives() {
        let recovered = EventTapHealth.evaluate(now: origin.addingTimeInterval(8),
            secondsSinceSystemInput: 1, secondsSinceOurCallback: 0, mismatchSince: origin)
        #expect(recovered.mismatchSince == nil)
        let next = EventTapHealth.evaluate(now: origin.addingTimeInterval(15),
            secondsSinceSystemInput: 1, secondsSinceOurCallback: 2,
            mismatchSince: recovered.mismatchSince)
        #expect(!next.isDeaf)
        #expect(next.mismatchSince == origin.addingTimeInterval(15))
    }

    @Test("첫 콜백이 없어도 시작 시각을 기준으로 유예 후 감지한다")
    func missingFirstCallback() {
        let first = EventTapHealth.evaluate(now: origin.addingTimeInterval(10),
            secondsSinceSystemInput: 1, secondsSinceOurCallback: 10, mismatchSince: nil)
        #expect(!first.isDeaf)
        let later = EventTapHealth.evaluate(now: origin.addingTimeInterval(20),
            secondsSinceSystemInput: 1, secondsSinceOurCallback: 20,
            mismatchSince: first.mismatchSince)
        #expect(later.isDeaf)
    }

    @Test("50ms 이내 역전은 측정 오차로 처리한다")
    func toleratesSamplingSkew() {
        let result = EventTapHealth.evaluate(now: origin.addingTimeInterval(30),
            secondsSinceSystemInput: 1, secondsSinceOurCallback: 1.05, mismatchSince: origin)
        #expect(!result.isDeaf)
        #expect(result.mismatchSince == nil)
    }

    @Test("열린 회차는 귀먹음이 연속 두 번 확인되어야 닫는다")
    func requiresTwoDeafChecks() {
        var state = EventTapHealth.RecoveryState()
        #expect(observe(&state, at: 5) == 0)
        #expect(observe(&state, at: 15) == 1)
        #expect(observe(&state, at: 20) == EventTapHealth.deafChecksBeforeClosingSession)
    }

    @Test("보안 입력은 누적 불일치와 연속 확인을 모두 지운다")
    func secureInputResetsEvidence() {
        var state = EventTapHealth.RecoveryState()
        _ = observe(&state, at: 5)
        #expect(observe(&state, at: 15) == 1)
        #expect(observe(&state, at: 20, secure: true) == 0)
        #expect(state.mismatchSince == nil)
        #expect(state.consecutiveDeafChecks == 0)
        #expect(observe(&state, at: 25) == 0)
        #expect(observe(&state, at: 35) == 1)
        #expect(observe(&state, at: 40) == 2)
    }

    @Test("점검 사이 콜백이 오면 연속 귀먹음 확인은 다시 시작한다")
    func callbackResetsConsecutiveChecks() {
        var state = EventTapHealth.RecoveryState()
        _ = observe(&state, at: 5)
        _ = observe(&state, at: 15)
        state.receivedCallback()
        #expect(observe(&state, at: 20) == 0)
        #expect(observe(&state, at: 30) == 1)
    }

    @Test("생성만으로는 복구가 아니며 재시도 간격은 300초까지 늘어난다")
    func backsOffUntilCallback() {
        var state = EventTapHealth.RecoveryState()
        _ = observe(&state, at: 5)
        _ = observe(&state, at: 15)
        var time = 15.0
        for delay in [5.0, 10, 20, 40, 80, 160, 300, 300] {
            state.didAttemptRecovery(at: origin.addingTimeInterval(time))
            #expect(state.recoveryDelay == delay)
            #expect(observe(&state, at: time + delay - 1) == 0)
            time += delay
            #expect(observe(&state, at: time) > 0)
        }
        #expect(state.recoveryAttempts == 8)
        state.receivedCallback()
        #expect(state.recoveryDelay == 0)
        #expect(state.nextRecoveryAt == nil)
        #expect(state.recoveryAttempts == 0)
    }

    @Test("보안 입력을 건너뛰어도 재시도 백오프는 보존한다")
    func secureInputPreservesBackoff() {
        var state = EventTapHealth.RecoveryState()
        state.didAttemptRecovery(at: origin)
        _ = observe(&state, at: 1, secure: true)
        #expect(state.recoveryDelay == 5)
        #expect(state.nextRecoveryAt == origin.addingTimeInterval(5))
    }

    private func observe(_ state: inout EventTapHealth.RecoveryState,
                         at time: Double, secure: Bool = false) -> Int {
        state.observe(now: origin.addingTimeInterval(time), secondsSinceSystemInput: time - 1,
            secondsSinceOurCallback: time, isSecureInput: secure)
    }
}

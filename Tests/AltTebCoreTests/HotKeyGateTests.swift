import Carbon
import CoreGraphics
import Foundation
import Testing

@testable import AltTebCore

@Suite("핫키 중복 억제와 모디파이어 변환")
struct HotKeyGateTests {
    private let origin = Date(timeIntervalSinceReferenceDate: 0)

    @Test("첫 입력은 어느 입구든 받아들인다")
    func firstTrigger() {
        for source in [HotKeyGate.TriggerSource.tap, .hotKey] {
            #expect(HotKeyGate.shouldAccept(source, now: origin,
                lastTapTriggerAt: nil, lastHotKeyTriggerAt: nil))
        }
    }

    @Test("다른 입구에서 10ms 전에 수락했으면 두 방향 모두 억제한다")
    func crossSourceDuplicate() {
        let now = origin.addingTimeInterval(0.01)
        #expect(!HotKeyGate.shouldAccept(.hotKey, now: now,
            lastTapTriggerAt: origin, lastHotKeyTriggerAt: nil))
        #expect(!HotKeyGate.shouldAccept(.tap, now: now,
            lastTapTriggerAt: nil, lastHotKeyTriggerAt: origin))
    }

    @Test("같은 입구의 빠른 연타와 자동 반복은 두 방향 모두 보존한다")
    func sameSourceRepeat() {
        let now = origin.addingTimeInterval(0.01)
        #expect(HotKeyGate.shouldAccept(.tap, now: now,
            lastTapTriggerAt: origin, lastHotKeyTriggerAt: nil))
        #expect(HotKeyGate.shouldAccept(.hotKey, now: now,
            lastTapTriggerAt: nil, lastHotKeyTriggerAt: origin))
    }

    @Test("50ms 직전은 억제하고 경계부터 다음 누름을 받는다")
    func duplicateBoundary() {
        for source in [HotKeyGate.TriggerSource.tap, .hotKey] {
            #expect(!HotKeyGate.shouldAccept(source, now: origin.addingTimeInterval(0.049),
                lastTapTriggerAt: origin, lastHotKeyTriggerAt: origin))
            #expect(HotKeyGate.shouldAccept(source, now: origin.addingTimeInterval(0.05),
                lastTapTriggerAt: origin, lastHotKeyTriggerAt: origin))
        }
    }

    @Test("시계가 뒤로 갔다고 입력을 계속 삼키지 않는다")
    func clockMovedBackward() {
        #expect(HotKeyGate.shouldAccept(.tap, now: origin,
            lastTapTriggerAt: nil, lastHotKeyTriggerAt: origin.addingTimeInterval(1)))
    }

    @Test("억제 창은 전달한 값으로 판정한다")
    func customWindow() {
        #expect(!HotKeyGate.shouldAccept(.hotKey, now: origin.addingTimeInterval(0.2),
            lastTapTriggerAt: origin, lastHotKeyTriggerAt: nil, window: 0.3))
    }

    @Test("네 모디파이어는 각 Carbon 비트로 옮긴다")
    func individualModifiers() {
        let pairs: [(CGEventFlags, UInt32)] = [
            (.maskAlternate, UInt32(optionKey)), (.maskCommand, UInt32(cmdKey)),
            (.maskControl, UInt32(controlKey)), (.maskShift, UInt32(shiftKey)),
        ]
        for (flags, expected) in pairs {
            #expect(ShortcutSpec.carbonModifiers(from: flags) == expected)
        }
    }

    @Test("복합 모디파이어는 OR하고 caps lock 잡음은 버린다")
    func combinedModifiers() {
        #expect(ShortcutSpec.carbonModifiers(from: [.maskAlternate, .maskCommand, .maskAlphaShift])
            == UInt32(optionKey | cmdKey))
        #expect(ShortcutSpec.carbonModifiers(from: ShortcutSpec.comparableModifiers)
            == UInt32(optionKey | cmdKey | controlKey | shiftKey))
    }

    @Test("빈 모디파이어와 잡음만 있는 입력은 등록할 조합이 없다")
    func emptyModifiers() {
        #expect(ShortcutSpec.carbonModifiers(from: []) == 0)
        #expect(ShortcutSpec.carbonModifiers(from: [.maskAlphaShift, .maskSecondaryFn]) == 0)
    }

    @Test("탭 선행 뒤 핫키 중복은 선택을 두 칸 움직이지 않는다")
    func tapFirst() {
        var session = TriggerSession()
        #expect(session.trigger(.tap, at: origin).action == .open(selectedIndex: 1))
        #expect(session.trigger(.hotKey, at: origin.addingTimeInterval(0.01)).action == .none)
        #expect(session.machine.state == .active(selectedIndex: 1))
    }

    @Test("핫키 선행 뒤 탭 중복은 소비하고 선택을 유지한다")
    func hotKeyFirst() {
        var session = TriggerSession()
        #expect(session.trigger(.hotKey, at: origin).action == .open(selectedIndex: 1))
        let duplicate = session.trigger(.tap, at: origin.addingTimeInterval(0.01))
        #expect(duplicate.action == .none)
        #expect(duplicate.decision == .consume)
        #expect(session.machine.state == .active(selectedIndex: 1))
    }

    @Test("확정 후 도착한 창 안의 지연 중복은 새 회차를 열지 않는다")
    func delayedDuplicate() {
        for first in [HotKeyGate.TriggerSource.tap, .hotKey] {
            var session = TriggerSession()
            _ = session.trigger(first, at: origin)
            #expect(session.machine.apply(.holdReleased, windowCount: 3) == .commit(selectedIndex: 1))
            let other: HotKeyGate.TriggerSource = first == .tap ? .hotKey : .tap
            #expect(session.trigger(other, at: origin.addingTimeInterval(0.04)).action == .none)
            #expect(session.machine.state == .idle)
        }
    }

    @Test("별개 연속 누름은 세 창을 순환하고 같은 입구 연타도 보존한다")
    func separatePresses() {
        var session = TriggerSession()
        #expect(session.trigger(.hotKey, at: origin).action == .open(selectedIndex: 1))
        #expect(session.trigger(.tap, at: origin.addingTimeInterval(0.2)).action == .moveSelection(to: 2))
        #expect(session.trigger(.tap, at: origin.addingTimeInterval(0.21)).action == .moveSelection(to: 0))
        #expect(session.machine.apply(.holdReleased, windowCount: 3) == .commit(selectedIndex: 0))
    }

    @Test("거절한 입력은 억제 시각을 늘려 다음 누름을 삼키지 않는다")
    func rejectionDoesNotExtendWindow() {
        var session = TriggerSession()
        _ = session.trigger(.hotKey, at: origin)
        _ = session.trigger(.tap, at: origin.addingTimeInterval(0.04))
        #expect(session.trigger(.tap, at: origin.addingTimeInterval(0.06)).action == .moveSelection(to: 2))
        #expect(session.trigger(.hotKey, at: origin.addingTimeInterval(0.08)).action == .none)
        #expect(session.trigger(.hotKey, at: origin.addingTimeInterval(0.12)).action == .moveSelection(to: 0))
    }
}

/// UI 없이 실제 관문과 상태 기계를 연결해 선택·확정 결과까지 검사한다.
private struct TriggerSession {
    var machine = SwitcherStateMachine()
    private var lastTapTriggerAt: Date?
    private var lastHotKeyTriggerAt: Date?

    mutating func trigger(
        _ source: HotKeyGate.TriggerSource, at now: Date
    ) -> (action: SwitcherAction, decision: EventTap.Decision) {
        guard HotKeyGate.shouldAccept(source, now: now,
            lastTapTriggerAt: lastTapTriggerAt, lastHotKeyTriggerAt: lastHotKeyTriggerAt)
        else { return (.none, .consume) }
        switch source {
        case .tap: lastTapTriggerAt = now
        case .hotKey: lastHotKeyTriggerAt = now
        }
        let action = machine.apply(.triggerPressed(reverse: false), windowCount: 3)
        return (action, .consume)
    }
}

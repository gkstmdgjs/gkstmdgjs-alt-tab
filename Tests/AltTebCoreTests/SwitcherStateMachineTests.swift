import Testing

@testable import AltTebCore

@Suite("SwitcherStateMachine")
struct SwitcherStateMachineTests {
    /// 창이 하나뿐이면 전환할 상대가 없다. 이때 Tab을 삼키면 편집 중인 문서에 들어가야 할
    /// 탭 문자가 사라진다.
    @Test("창이 2개 미만이면 열리지 않는다")
    func ignoresWhenNothingToSwitchTo() {
        var machine = SwitcherStateMachine()
        #expect(machine.apply(.triggerPressed(reverse: false), windowCount: 1) == .none)
        #expect(machine.isActive == false)
    }

    /// Windows Alt+Tab과 같은 동작. 한 번 눌렀다 떼면 직전 창으로 간다.
    @Test("처음 열면 직전 창이 선택된다")
    func opensOnPreviousWindow() {
        var machine = SwitcherStateMachine()
        #expect(machine.apply(.triggerPressed(reverse: false), windowCount: 4) == .open(selectedIndex: 1))
    }

    @Test("Shift와 함께 열면 가장 오래된 창이 선택된다")
    func opensOnOldestWindowWhenReversed() {
        var machine = SwitcherStateMachine()
        #expect(machine.apply(.triggerPressed(reverse: true), windowCount: 4) == .open(selectedIndex: 3))
    }

    /// 이름순처럼 MRU가 아닌 정렬에서는 현재 창이 목록 한가운데 있다.
    /// 그래도 Tab 한 번은 "지금 창의 다음"이어야 한다.
    @Test("현재 창이 앞이 아니어도 그 다음이 선택된다")
    func opensRelativeToCurrentWindow() {
        var machine = SwitcherStateMachine()
        let action = machine.apply(.triggerPressed(reverse: false), windowCount: 5, currentIndex: 2)
        #expect(action == .open(selectedIndex: 3))
    }

    @Test("현재 창이 마지막이면 처음으로 넘어간다")
    func wrapsAroundFromLastWindow() {
        var machine = SwitcherStateMachine()
        let action = machine.apply(.triggerPressed(reverse: false), windowCount: 3, currentIndex: 2)
        #expect(action == .open(selectedIndex: 0))
    }

    @Test("현재 창 기준으로 역방향도 동작한다")
    func opensBackwardRelativeToCurrentWindow() {
        var machine = SwitcherStateMachine()
        let action = machine.apply(.triggerPressed(reverse: true), windowCount: 5, currentIndex: 2)
        #expect(action == .open(selectedIndex: 1))
    }

    @Test("반복해서 누르면 순환한다")
    func cyclesForward() {
        var machine = SwitcherStateMachine()
        _ = machine.apply(.triggerPressed(reverse: false), windowCount: 3)
        #expect(machine.apply(.triggerPressed(reverse: false), windowCount: 3) == .moveSelection(to: 2))
        #expect(machine.apply(.triggerPressed(reverse: false), windowCount: 3) == .moveSelection(to: 0))
        #expect(machine.apply(.triggerPressed(reverse: false), windowCount: 3) == .moveSelection(to: 1))
    }

    @Test("역방향으로도 순환한다")
    func cyclesBackward() {
        var machine = SwitcherStateMachine()
        _ = machine.apply(.triggerPressed(reverse: false), windowCount: 3)
        #expect(machine.apply(.triggerPressed(reverse: true), windowCount: 3) == .moveSelection(to: 0))
        #expect(machine.apply(.triggerPressed(reverse: true), windowCount: 3) == .moveSelection(to: 2))
    }

    @Test("모디파이어를 떼면 선택이 확정된다")
    func commitsOnHoldRelease() {
        var machine = SwitcherStateMachine()
        _ = machine.apply(.triggerPressed(reverse: false), windowCount: 3)
        _ = machine.apply(.triggerPressed(reverse: false), windowCount: 3)

        #expect(machine.apply(.holdReleased, windowCount: 3) == .commit(selectedIndex: 2))
        #expect(machine.isActive == false)
    }

    @Test("Esc는 전환 없이 닫는다")
    func dismissesOnCancel() {
        var machine = SwitcherStateMachine()
        _ = machine.apply(.triggerPressed(reverse: false), windowCount: 3)

        #expect(machine.apply(.cancelled, windowCount: 3) == .dismiss)
        #expect(machine.isActive == false)
    }

    /// 스위처와 무관하게 사용자가 Option을 눌렀다 떼거나 마우스를 움직이는 일은 늘 일어난다.
    @Test("닫힌 상태의 입력은 무시된다")
    func ignoresInputWhileIdle() {
        var machine = SwitcherStateMachine()
        #expect(machine.apply(.holdReleased, windowCount: 3) == .none)
        #expect(machine.apply(.cancelled, windowCount: 3) == .none)
        #expect(machine.apply(.pointerMoved(to: 2), windowCount: 3) == .none)
        #expect(machine.apply(.pointerClicked(at: 2), windowCount: 3) == .none)
    }

    @Test("마우스를 올리면 선택이 그 셀로 옮겨간다")
    func movesSelectionOnHover() {
        var machine = SwitcherStateMachine()
        _ = machine.apply(.triggerPressed(reverse: false), windowCount: 4)

        #expect(machine.apply(.pointerMoved(to: 3), windowCount: 4) == .moveSelection(to: 3))
    }

    /// 마우스가 이미 선택된 셀 위에서 움직일 때마다 다시 그리면 낭비다.
    @Test("이미 선택된 셀 위의 호버는 무시된다")
    func ignoresHoverOnCurrentSelection() {
        var machine = SwitcherStateMachine()
        _ = machine.apply(.triggerPressed(reverse: false), windowCount: 4)

        #expect(machine.apply(.pointerMoved(to: 1), windowCount: 4) == .none)
    }

    /// 모디파이어를 누르고 있는 중이라도 클릭은 그 자리에서 확정한다.
    @Test("클릭하면 즉시 확정된다")
    func commitsOnClick() {
        var machine = SwitcherStateMachine()
        _ = machine.apply(.triggerPressed(reverse: false), windowCount: 4)

        #expect(machine.apply(.pointerClicked(at: 2), windowCount: 4) == .commit(selectedIndex: 2))
        #expect(machine.isActive == false)
    }

    /// 스위처가 열린 사이에 창이 닫히면 스냅샷보다 개수가 줄어든 채로 순환 요청이 온다.
    @Test("창 개수가 줄어도 인덱스가 범위를 벗어나지 않는다")
    func staysInBoundsWhenWindowCountShrinks() {
        var machine = SwitcherStateMachine()
        _ = machine.apply(.triggerPressed(reverse: false), windowCount: 5)
        _ = machine.apply(.triggerPressed(reverse: false), windowCount: 5)

        let action = machine.apply(.triggerPressed(reverse: false), windowCount: 2)
        #expect(action == .moveSelection(to: 1))
    }
}

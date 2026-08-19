enum SwitcherState: Equatable {
    case idle
    case active(selectedIndex: Int)
}

enum SwitcherInput: Equatable {
    /// 트리거 키(기본 Tab)를 눌렀다. reverse는 Shift가 함께 눌린 경우.
    case triggerPressed(reverse: Bool)
    /// 유지 모디파이어(기본 Option)를 뗐다 — 선택 확정.
    case holdReleased
    /// Esc 등으로 취소했다.
    case cancelled
    /// 마우스가 셀 위로 올라갔다.
    case pointerMoved(to: Int)
    /// 셀을 클릭했다 — 모디파이어와 무관하게 즉시 확정.
    case pointerClicked(at: Int)
}

enum SwitcherAction: Equatable {
    case none
    case open(selectedIndex: Int)
    case moveSelection(to: Int)
    case commit(selectedIndex: Int)
    case dismiss
}

/// 스위처의 선택 상태 전이. 이벤트·UI와 분리해 순수 로직으로 둔다.
struct SwitcherStateMachine {
    /// 전환할 상대가 없으면 스위처를 띄우지 않는다. 이때 Tab은 원래 앱으로 흘려보내야 한다.
    private static let minimumWindowCount = 2

    private(set) var state: SwitcherState = .idle

    var isActive: Bool {
        state != .idle
    }

    /// - Parameter currentIndex: 목록에서 지금 쓰고 있는 창의 위치. 첫 선택은 여기서 한 칸 움직인 곳이다.
    ///   최근 사용순 정렬에서는 0이라 기존처럼 "직전 창"이 잡히고, 이름순처럼 다른 정렬에서도
    ///   Tab 한 번의 의미가 그대로 유지된다.
    mutating func apply(
        _ input: SwitcherInput,
        windowCount: Int,
        currentIndex: Int = 0
    ) -> SwitcherAction {
        switch (state, input) {
        case (.idle, .triggerPressed(let reverse)):
            guard windowCount >= Self.minimumWindowCount else { return .none }
            let index = Self.wrap(currentIndex + (reverse ? -1 : 1), count: windowCount)
            state = .active(selectedIndex: index)
            return .open(selectedIndex: index)

        case (.active(let current), .triggerPressed(let reverse)):
            let next = Self.wrap(current + (reverse ? -1 : 1), count: windowCount)
            state = .active(selectedIndex: next)
            return .moveSelection(to: next)

        case (.active(let current), .holdReleased):
            state = .idle
            return .commit(selectedIndex: current)

        case (.active, .cancelled):
            state = .idle
            return .dismiss

        case (.active, .pointerMoved(let index)):
            let clamped = Self.wrap(index, count: windowCount)
            guard case .active(let current) = state, current != clamped else { return .none }
            state = .active(selectedIndex: clamped)
            return .moveSelection(to: clamped)

        case (.active, .pointerClicked(let index)):
            state = .idle
            return .commit(selectedIndex: Self.wrap(index, count: windowCount))

        // 스위처가 닫힌 상태의 입력은 모두 무시한다.
        case (.idle, .holdReleased), (.idle, .cancelled),
             (.idle, .pointerMoved), (.idle, .pointerClicked):
            return .none
        }
    }

    /// 스위처가 열려 있는 동안 창이 닫히는 경우가 있어 항상 범위 안으로 접는다.
    private static func wrap(_ index: Int, count: Int) -> Int {
        guard count > 0 else { return 0 }
        return ((index % count) + count) % count
    }
}

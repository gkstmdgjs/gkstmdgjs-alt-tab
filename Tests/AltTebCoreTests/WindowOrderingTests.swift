import ApplicationServices
import Testing

@testable import AltTebCore

@Suite("WindowOrdering")
struct WindowOrderingTests {
    /// 실제 창을 가진 항목. AXUIElement 생성 자체는 권한 없이도 되므로 핸들만 만들어 쓴다.
    private func window(
        pid: pid_t,
        app: String,
        title: String,
        minimized: Bool = false
    ) -> WindowInfo {
        let handle = WindowHandle(AXUIElementCreateApplication(pid))
        return WindowInfo(
            // 창 번호를 얻지 못한 손접근성 창. 정렬은 신원의 종류를 보지 않으므로 어느 쪽이든 같다.
            id: .handle(handle),
            windowID: nil,
            handle: handle,
            ownerPID: pid,
            ownerName: app,
            ownerBundleIdentifier: nil,
            title: title,
            isMinimized: minimized,
            frame: .zero
        )
    }

    /// 손접근성에 창을 노출하지 않는 앱 항목.
    private func windowlessApp(pid: pid_t, app: String) -> WindowInfo {
        WindowInfo(
            id: .application(pid),
            windowID: nil,
            handle: nil,
            ownerPID: pid,
            ownerName: app,
            ownerBundleIdentifier: nil,
            title: "",
            isMinimized: false,
            frame: .zero
        )
    }

    private func sorted(
        _ windows: [WindowInfo],
        by order: WindowOrder,
        focus: [pid_t: Int] = [:],
        creation: [pid_t: Int] = [:]
    ) -> [String] {
        WindowOrdering.sorted(
            windows,
            by: order,
            focusRank: { identity in
                windows.first { $0.id == identity }.flatMap { focus[$0.ownerPID] } ?? 0
            },
            creationRank: { identity in
                windows.first { $0.id == identity }.flatMap { creation[$0.ownerPID] } ?? 0
            }
        )
        .map(\.displayTitle)
    }

    @Test("이름순은 앱 이름을 먼저 본다")
    func sortsByApplicationName() {
        let windows = [
            window(pid: 1, app: "Safari", title: "b"),
            window(pid: 2, app: "Finder", title: "a"),
            window(pid: 3, app: "Mail", title: "c"),
        ]
        #expect(sorted(windows, by: .alphabetical) == ["a", "c", "b"])
    }

    @Test("같은 앱 안에서는 창 제목순")
    func sortsByTitleWithinSameApplication() {
        let windows = [
            window(pid: 1, app: "Safari", title: "다"),
            window(pid: 1, app: "Safari", title: "가"),
            window(pid: 1, app: "Safari", title: "나"),
        ]
        // 같은 pid라 핸들이 겹치므로 제목만 확인한다.
        #expect(sorted(windows, by: .alphabetical) == ["가", "나", "다"])
    }

    @Test("최근 생성순은 나중에 생긴 창이 앞")
    func sortsByCreationDescending() {
        let windows = [
            window(pid: 1, app: "A", title: "먼저"),
            window(pid: 2, app: "B", title: "나중"),
        ]
        let result = sorted(windows, by: .recentlyCreated, creation: [1: 0, 2: 5])
        #expect(result == ["나중", "먼저"])
    }

    @Test("최근 사용순은 MRU 순번을 따른다")
    func sortsByFocusAscending() {
        let windows = [
            window(pid: 1, app: "A", title: "오래됨"),
            window(pid: 2, app: "B", title: "최근"),
        ]
        let result = sorted(windows, by: .recentlyFocused, focus: [1: 3, 2: 0])
        #expect(result == ["최근", "오래됨"])
    }

    /// 최소화된 창을 따로 뒤로 밀면 같은 앱이 목록 여기저기에 흩어져 이름순이 깨진다.
    @Test("최소화된 창도 이름 위치 그대로 정렬된다")
    func keepsMinimizedWindowsInAlphabeticalPosition() {
        let windows = [
            window(pid: 1, app: "AAA", title: "최소화", minimized: true),
            window(pid: 2, app: "ZZZ", title: "보통"),
        ]
        #expect(sorted(windows, by: .alphabetical) == ["최소화", "보통"])
    }

    @Test("창을 못 읽은 앱도 이름 위치 그대로 정렬된다")
    func keepsWindowlessAppsInAlphabeticalPosition() {
        let windows = [
            windowlessApp(pid: 1, app: "MMM"),
            window(pid: 2, app: "ZZZ", title: "최소화", minimized: true),
            window(pid: 3, app: "AAA", title: "보통"),
        ]
        #expect(sorted(windows, by: .alphabetical) == ["보통", "MMM", "최소화"])
    }

    @Test("현재 창의 위치를 찾는다")
    func findsCurrentWindowIndex() {
        let windows = [
            windowlessApp(pid: 1, app: "A"),
            windowlessApp(pid: 2, app: "B"),
            windowlessApp(pid: 3, app: "C"),
        ]
        #expect(WindowOrdering.indexOfCurrentWindow(in: windows, current: .application(3)) == 2)
    }

    /// 현재 창이 필터로 걸러진 경우에도 목록 앞에서 출발해야 한다.
    @Test("현재 창이 목록에 없으면 0을 돌려준다")
    func fallsBackToFirstIndex() {
        let windows = [windowlessApp(pid: 1, app: "A")]
        #expect(WindowOrdering.indexOfCurrentWindow(in: windows, current: .application(99)) == 0)
        #expect(WindowOrdering.indexOfCurrentWindow(in: windows, current: nil) == 0)
    }
}

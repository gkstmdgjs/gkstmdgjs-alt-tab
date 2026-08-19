import CoreGraphics

@testable import AltTebCore

/// 실제 기계에서 기록한 **원시 창 목록**. 판정을 바꿔도 이 값은 그대로 둔다.
///
/// 자가 진단(`--selftest`)의 `걸러내기 전 원본 창 목록`과 실행 로그에서 그대로 옮겼다. 담는
/// 것은 시스템이 답한 값뿐이고 **파생된 것은 담지 않는다** — "진짜 창인가"는 그때그때 판정이
/// 내리므로, 판정을 고쳐도 기록은 살아 있다.
///
/// - Important: **숫자를 손으로 고쳐 테스트를 통과시키지 않는다.** 동작이 바뀌었으면 기대값을
///   바꾸고, 시스템이 바뀌었으면 다시 재서 기록을 갱신하되 왜 바뀌었는지부터 확인한다.
///   자가 진단이 같은 값을 매번 다시 찍으므로 어긋나면 그때 드러난다.
enum RecordedWindows {
    private static func window(
        _ windowID: CGWindowID,
        _ pid: pid_t,
        _ width: CGFloat,
        _ height: CGFloat,
        layer: Int = 0,
        alpha: Double = 1.0,
        onScreen: Bool = false,
        title: String = ""
    ) -> RawWindow {
        RawWindow(
            windowID: windowID,
            ownerPID: pid,
            layer: layer,
            alpha: alpha,
            isOnScreen: onScreen,
            bounds: CGRect(x: 0, y: 0, width: width, height: height),
            title: title
        )
    }

    /// 카카오톡, 창을 모두 닫고 잠시 지난 뒤. (자가 진단 2026-08-07, macOS 26, pid 648)
    ///
    /// 남은 것은 전부 30~33px 높이의 조각이다. 화면 폭만 한 것도 있어 **한 변만 보면 통과한다** —
    /// `WindowSelection.minimumSide`가 양변을 다 보는 이유다.
    static let kakaoTalkAfterClosingAll: [RawWindow] = [
        window(36861, 648, 3008, 30),
        window(36860, 648, 3008, 30),
        window(36859, 648, 3008, 30),
        window(36858, 648, 3008, 30),
        window(36779, 648, 1920, 30),
        window(36778, 648, 1920, 30),
        window(36775, 648, 1920, 30),
        window(36774, 648, 1920, 30),
        window(36673, 648, 1470, 33),
        window(36672, 648, 1470, 33),
        window(36671, 648, 1470, 33),
        window(36670, 648, 1470, 33),
        // 레이어가 다른 것들. **크기·투명도를 보기 전에** 일반 창이 아니라 제외된다.
        // (3966의 alpha는 관측 때마다 달라진다 — 레이어로 이미 갈리므로 판정에 닿지 않는다.)
        window(3966, 648, 71, 18, layer: 103),
        window(73, 648, 64, 64, layer: 3),
    ]

    /// Finder, 창을 모두 닫고 잠시 지난 뒤. (자가 진단 2026-08-07, macOS 26, pid 9864)
    static let finderAfterClosingAll: [RawWindow] = [
        window(36913, 9864, 3008, 30),
        window(36911, 9864, 3008, 30),
        window(36909, 9864, 3008, 30),
        window(36908, 9864, 3008, 30),
        window(36900, 9864, 1920, 30),
        window(36899, 9864, 1920, 30),
        window(36898, 9864, 1920, 30),
        window(36897, 9864, 1920, 30),
        window(36895, 9864, 1470, 33),
        window(36893, 9864, 1470, 33),
        window(36890, 9864, 1470, 33),
        window(36876, 9864, 1470, 33),
        window(36966, 9864, 64, 64),
    ]

    /// Finder, **창을 닫은 직후.** (실행 로그 2026-08-07 10:17, macOS 26)
    ///
    /// 위의 조각들과 달리 **닫히기 전 크기 그대로**이고 화면에는 없다. 크기 문턱을 넉넉히
    /// 넘으므로 목록에 잡히고 자리도 답하는데, 캡처만 `실패`한다
    /// (`docs/verified-system-behaviors.md`의 "닫은 직후에는…").
    static let finderJustClosed: [RawWindow] = [
        window(37353, 9864, 926, 442, title: "home"),
    ]

    /// Google Chrome, 창 3개가 정상적으로 떠 있을 때. (자가 진단 2026-08-07, pid 643)
    static let chromeThreeWindows: [RawWindow] = [
        window(34515, 643, 1470, 922, onScreen: true, title: "Google Calendar - Chrome"),
        window(1215, 643, 1920, 1049, onScreen: true, title: "Sports Backoffice - Chrome"),
        window(149, 643, 1920, 1049, onScreen: true, title: "Claude - Chrome"),
    ]
}

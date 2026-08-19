import CoreGraphics

/// 시스템 창 목록(`CGWindowListCopyWindowInfo`)의 항목 하나를 **그대로** 담은 값.
///
/// **파생된 것은 담지 않는다.** "진짜 창인가" · "최소화됐는가" 같은 판정은 이 값을 보고 따로
/// 내린다. 그래야 판정을 바꿔도 기록해 둔 원시 값은 그대로 쓸 수 있다 —
/// `Tests/AltTebCoreTests/RealWorld`의 코퍼스가 그 전제 위에 있다.
///
/// 시스템 딕셔너리를 여기서 한 번만 뜯고, 그 뒤로는 이 값만 다룬다. 판정이 딕셔너리를 직접
/// 뒤지면 테스트가 시스템 없이는 그 판정을 부를 수 없다.
struct RawWindow: Equatable, Sendable {
    let windowID: CGWindowID
    let ownerPID: pid_t
    /// 일반 창은 0. 메뉴·독·상태 항목 등은 다른 값을 쓴다.
    let layer: Int
    /// 0이면 그림자·클릭 영역용 보조 창이다.
    let alpha: Double
    /// **"보이는가"가 아니라 "화면에 올라와 있는가"다.** 다른 창에 완전히 가려져 있어도 참이고,
    /// 최소화·앱 숨김·다른 Space·닫힘일 때 거짓이 된다(`docs/verified-system-behaviors.md`).
    let isOnScreen: Bool
    /// 좌상단 원점의 화면 좌표.
    let bounds: CGRect
    /// 화면 기록 권한이 있어야 채워진다. 없으면 빈 문자열이다.
    let title: String
}

extension RawWindow {
    /// 시스템 딕셔너리 하나를 값으로 옮긴다. **여기까지가 시스템과 닿는 유일한 자리다.**
    ///
    /// 창 번호나 자리를 읽지 못하면 다룰 수 없는 항목이므로 nil이다.
    init?(entry: [String: Any]) {
        guard let windowID = entry[kCGWindowNumber as String] as? CGWindowID,
              let ownerPID = entry[kCGWindowOwnerPID as String] as? pid_t,
              let rawBounds = entry[kCGWindowBounds as String] as? [String: CGFloat],
              let bounds = CGRect(dictionaryRepresentation: rawBounds as CFDictionary)
        else { return nil }

        self.windowID = windowID
        self.ownerPID = ownerPID
        self.layer = entry[kCGWindowLayer as String] as? Int ?? -1
        self.alpha = entry[kCGWindowAlpha as String] as? Double ?? 1
        self.isOnScreen = entry[kCGWindowIsOnscreen as String] as? Bool ?? false
        self.bounds = bounds
        self.title = entry[kCGWindowName as String] as? String ?? ""
    }
}

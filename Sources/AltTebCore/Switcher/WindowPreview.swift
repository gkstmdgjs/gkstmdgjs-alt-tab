import AppKit

/// 선택 중인 창의 미리보기를 맡는다.
///
/// 그 창을 계속 다시 찍어 원래 자리에 겹친다. 실제 창을 앞으로 올리지 않으므로 창 순서도
/// 최근 사용순도 헝클어지지 않는다.
///
/// **창이 없는 앱에는 미리보기를 띄우지 않는다.** 찍을 대상이 없고 자리도 알 수 없다. 한때
/// 그런 앱(카카오톡·Finder)의 창을 미리 열어 지금 모습을 만들었으나 걷어냈다 — 열기 요청은
/// 보내고 나면 취소할 수 없어 넘기는 길에 스친 앱마다 창이 떴고, 그것들을 되돌리는 일이
/// 계속 어긋나 화면에 남았다. 머무름 지연을 두어 요청을 줄여 봐도 마찬가지였다.
/// **조사한 macOS 전환기·창 관리자 다섯 곳이 모두 같은 자리에 있다**(`docs/alt-tab-macos-gaps.md`)
/// — 창이 없으면 미리보기도 없고, 창은 확정할 때만 연다.
///
/// 그 상태는 목록 셀이 알린다. 아이콘과 "열린 창 없음" 점선 테두리가 캡처를 기다리는 칸과
/// 구분해 준다(`WindowCellView.updateEmptyWindowFrame`).
///
/// 스위처 패널과 분리해 둔 이유가 있다. 미리보기는 **비동기 작업이 서로 맞물려** 돌아간다
/// (다시 찍기 · 전환이 끝나기를 기다리기). 목록을 그리는 일과 섞어 두면 어느 작업이 언제
/// 취소되는지 따라가기 어렵다.
@MainActor
final class WindowPreview {
    /// 선택 중인 창의 자리를 다시 맞추는 간격. 창이 움직이는 것을 따라가야 해서 촘촘하다.
    private static let followInterval = 50
    /// 그림이 이미 있을 때 몇 번에 한 번 다시 찍을지. 250ms마다이며, 살아 움직이는 것으로
    /// 보이기엔 충분하고 한 장에 10~30ms 드는 캡처를 매번 하지는 않는 선이다.
    ///
    /// **아직 보여줄 그림이 없으면 매번 찍는다.** 이 주기는 움직임을 따라가기 위한 것이지
    /// 첫 그림을 기다리는 시간이 아니다. 예전에 둘을 같은 값으로 두어, 창이 뜬 뒤에도 그림이
    /// 250ms 늦게 나타났다.
    private static let capturesEvery = 5

    /// 고른 창이 올라오기를 기다리는 간격과 횟수. 곱한 값이 미리보기를 붙들어 두는 최대 시간이다.
    /// 이미 열린 창은 대개 첫 확인에서 끝나고, 창을 새로 여는 앱만 오래 걸린다.
    private static let holdInterval = 25
    private static let holdAttempts = 60

    /// 계측 로그의 비율 단위를 기존 백분율로 유지한다.
    private static let percentageMultiplier: CGFloat = 100

    private let panel = PreviewPanel()
    private let thumbnails: ThumbnailStore
    // 재촬영 결과는 캐시에 없으므로 실제 띄운 그림의 크기를 따로 기억한다.
    private var displayedImagePixelSize: CGSize?
    // 자리 조회는 매 틱 반복되므로 같은 회차의 사라짐 로그는 한 번만 남긴다.
    private var hasLoggedMissingWindow = false

    /// 선택 중인 창을 계속 다시 찍는 작업.
    private var refreshTask: Task<Void, Never>?
    /// 스위처를 닫은 뒤 고른 창이 뜨기를 기다리는 작업.
    private var holdTask: Task<Void, Never>?

    init(thumbnails: ThumbnailStore) {
        self.thumbnails = thumbnails
    }

    // MARK: - 회차의 시작과 끝

    /// 새 회차를 시작한다. 지난 회차에서 붙들어 두었던 미리보기를 걷는다.
    func restart() {
        hide()
        hasLoggedMissingWindow = false
    }

    /// 그 창의 미리보기를 띄운다. `window`가 nil이면 접는다.
    func update(to window: WindowInfo?, below switcher: NSWindow) {
        refreshTask?.cancel()

        guard Preferences.shared.previewSelectedWindow, let window else {
            hidePanel()
            return
        }

        // 선택이 바뀌는 이 순간의 화면 한 장으로 판단한다.
        draw(window, below: switcher, in: WindowServerSnapshot())
        startRefreshing(window, below: switcher)
    }

    /// 미리보기를 정리한다.
    ///
    /// - Parameter window: 사용자가 고른 창. 주어지면 그 창이 실제로 화면에 나타날 때까지
    ///   미리보기를 남겨 둔다. 먼저 걷으면 창이 올라오기 전의 옛 화면이 한 프레임 드러나 깜빡인다.
    func finish(revealing window: WindowInfo?) {
        refreshTask?.cancel()

        guard let window else {
            hide()
            return
        }
        hold(until: window)
    }

    func hide() {
        holdTask?.cancel()
        holdTask = nil
        hidePanel()
    }

    // MARK: - 그리기

    /// **보여줄 그림이 있어야만 띄운다.**
    ///
    /// 그림 없이 테두리만 세우지 않는다. 그림이 영영 오지 않는 창이 있기 때문이다 — 카카오톡·
    /// Finder는 창을 닫은 뒤 잠시 정상 크기의 창을 화면 밖에 남기는데, 목록에 잡히고 자리도
    /// 답하지만 캡처는 실패한다. 테두리부터 두르면 **닫히기 전 자리를 가리켰다가 사라지고**,
    /// 확정하면 창은 다른 자리에 열린다.
    ///
    /// 그림이 늦게 도착하는 창은 `recapture`가 받아 그때 띄운다. 스위처를 열 때 목록 전체를
    /// 동시에 찍어 두므로(`ThumbnailStore.load`) 대개 이미 캐시에 있다.
    private func draw(
        _ window: WindowInfo,
        below switcher: NSWindow,
        in snapshot: WindowServerSnapshot
    ) {
        let capture = thumbnails.cached(for: window)
        let place = frame(for: window, in: snapshot)
        guard let capture, let place else {
            // 계측 — 미리보기가 안 뜬 이유를 구분한다. 캐시가 빈 것과 자리를 모르는 것은 다른 문제다.
            Log.switcher.debug(
                """
                미리보기 접음 — 그림 \(capture == nil ? "없음" : "있음", privacy: .public) · \
                자리 \(place == nil ? "모름" : "있음", privacy: .public) · \
                창번호 \(window.windowID.map(String.init) ?? "없음", privacy: .public) · \
                \(window.ownerName, privacy: .public)
                """
            )
            if place == nil { logMissingWindow(window) }
            hidePanel()
            return
        }
        show(image: capture.image, frame: place, of: window, below: switcher)
    }

    private func show(image: CGImage, frame: CGRect, of window: WindowInfo, below switcher: NSWindow) {
        let size = CGSize(width: image.width, height: image.height)
        let skew = PreviewGeometry.aspectSkew(imagePixelSize: size, windowFrame: frame)
        guard PreviewGeometry.matchesAspect(skew: skew) else {
            logAspect(skew: skew, imagePixelSize: size, frame: frame, of: window)
            hidePanel()
            return
        }
        displayedImagePixelSize = size
        // 계측 — `미리보기 자리` 는 자리가 바뀔 때만 찍혀 '안 뜬 것'과 구분되지 않는다.
        Log.switcher.debug(
            """
            미리보기 띄움 — 창번호 \(window.windowID.map(String.init) ?? "없음", privacy: .public) · \
            \(window.ownerName, privacy: .public)
            """
        )
        panel.show(image: image, windowFrame: frame, identity: window.id, below: switcher)
    }

    private func hidePanel() {
        displayedImagePixelSize = nil
        panel.hide()
    }

    private func logMissingWindow(_ window: WindowInfo) {
        guard let windowID = window.windowID, !hasLoggedMissingWindow else { return }
        hasLoggedMissingWindow = true
        Log.switcher.debug("창 사라짐 — 창번호 \(windowID, privacy: .public) · \(window.ownerName, privacy: .public)")
    }

    private func follow(_ frame: CGRect, of window: WindowInfo) {
        if let size = displayedImagePixelSize {
            let skew = PreviewGeometry.aspectSkew(imagePixelSize: size, windowFrame: frame)
            guard PreviewGeometry.matchesAspect(skew: skew) else {
                logAspect(skew: skew, imagePixelSize: size, frame: frame, of: window)
                hidePanel()
                return
            }
        }
        panel.follow(frame, identity: window.id)
    }

    private func logAspect(skew: CGFloat, imagePixelSize: CGSize, frame: CGRect, of window: WindowInfo) {
        let percentage = skew.isFinite
            ? String(format: "%.0f", (skew * Self.percentageMultiplier).rounded(.towardZero))
            : "계산 불가"
        Log.switcher.debug(
            """
            미리보기 비율 어긋남 \(percentage, privacy: .public)% — \
            그림 \(imagePixelSize.width, privacy: .public)x\(imagePixelSize.height, privacy: .public) · \
            자리 \(frame.width, privacy: .public)x\(frame.height, privacy: .public) · \
            \(window.ownerName, privacy: .public)
            """
        )
    }

    private func startRefreshing(_ window: WindowInfo, below switcher: NSWindow) {
        refreshTask = Task { @MainActor [weak self] in
            var tick = 0
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(Self.followInterval))
                guard !Task.isCancelled, let self else { return }

                // 띄워 둔 미리보기는 자리를 자주 맞춘다. 창이 움직이면 뒤따라가야 한다.
                guard let currentFrame = frame(for: window, in: WindowServerSnapshot()) else {
                    hidePanel()
                    logMissingWindow(window)
                    continue
                }
                follow(currentFrame, of: window)

                // 아직 못 띄웠으면 매번 찍어 본다. 그림이 도착하는 순간이 곧 미리보기가 뜨는
                // 순간이라 늦추면 그대로 지연이 된다.
                tick += 1
                guard tick % (panel.hasImage ? Self.capturesEvery : 1) == 0 else { continue }
                await recapture(window, frame: currentFrame, below: switcher)
            }
        }
    }

    private func recapture(_ window: WindowInfo, frame captureFrame: CGRect, below switcher: NSWindow) async {
        guard let windowID = window.windowID else { return }

        // 못 찍었으면 있던 그림을 그대로 둔다. 한 번 실패했다고 미리보기가 깜빡이면 안 된다.
        // 한 번도 못 찍은 창이면 애초에 띄우지 않았으므로 여기서 접을 것도 없다.
        guard let image = await thumbnails.capture(windowID, named: window.ownerName, frame: captureFrame) else { return }
        // 찍는 데 10~30ms가 드는 사이 창이 움직였을 수 있어 자리는 지금 다시 묻는다.
        // 선택이 바뀌어 취소된 앞 작업이 새 선택의 패널을 지우면 안 된다.
        guard !Task.isCancelled else { return }
        guard let frame = frame(for: window, in: WindowServerSnapshot()) else {
            hidePanel()
            logMissingWindow(window)
            return
        }

        show(image: image, frame: frame, of: window, below: switcher)
    }

    // MARK: - 어디에 그리는가

    /// 미리보기를 놓을 자리. 알 수 없으면 nil이고, 그러면 미리보기를 띄우지 않는다.
    ///
    /// 번호가 있는 창은 전체 목록의 답이 최종이다. 옛 자리로 물러나면 사라진 창의 그림이 남는다.
    private func frame(for window: WindowInfo, in snapshot: WindowServerSnapshot) -> CGRect? {
        PreviewGeometry.place(
            windowID: window.windowID,
            liveFrame: window.windowID.flatMap { snapshot.frame(of: $0) },
            recordedFrame: window.frame,
            cachedFrame: thumbnails.cached(for: window)?.frame)
    }

    // MARK: - 전환이 끝나기를 기다리기

    private func hold(until window: WindowInfo) {
        holdTask?.cancel()
        panel.settle()

        // 도착 판정은 WindowActivator 한 곳에만 둔다. 여기서 따로 재면 활성화와 미리보기가
        // 서로 다른 잣대로 판단해 어긋난다.
        holdTask = Task { @MainActor [weak self] in
            for _ in 0..<Self.holdAttempts {
                try? await Task.sleep(for: .milliseconds(Self.holdInterval))
                guard !Task.isCancelled else { return }
                if WindowActivator.hasArrived(window) { break }
            }
            self?.hidePanel()
        }
    }
}

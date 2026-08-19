import AppKit
import CoreGraphics
import ScreenCaptureKit

/// 앱이 기대는 시스템 동작과 실제 경로를 돌려 보고 결과를 파일로 남긴다.
///
/// 이 앱의 판정은 대부분 macOS API가 무엇을 돌려주느냐에 기대는데, 그 API들은 짐작과 다르게
/// 동작하고 실패를 조용히 숨긴다. 눈으로 확인할 수단이 없으면 매번 추측으로 고치게 된다.
///
/// 권한이 서명에 묶여 있어 **별도 바이너리로는 확인되지 않는다.** 앱 자신이 돌아야 한다.
/// `--selftest <경로>`로 실행하면 이 진단만 수행하고 종료한다.
///
/// 검사하는 것 — 시스템 동작 계약 · 창 목록 조회 비용 · 앱별 캡처 경로 · 동시 캡처 안전성 ·
/// 스위처가 쓰는 흐름 그대로 · 창을 못 찾은 앱의 원본 목록.
@MainActor
enum SelfCheck {
    static let argument = "--selftest"

    /// 조회 비용을 잴 때 돌리는 횟수. 한 번만 재면 그때의 시스템 상태에 좌우된다.
    private static let costSampleCount = 20

    /// 초당 비용으로 환산할 때 쓰는 주기. `WindowPreview.followInterval`과 같은 값이며,
    /// 이 앱에서 창 목록을 가장 자주 훑는 루프다.
    private static let pollIntervalForProjection = 50.0

    /// 동시 캡처 비교에 쓸 창 수. alt-tab이 8-way로 돌리므로 같은 폭으로 잰다.
    private static let concurrentCaptureWidth = 8

    static func outputPath(from arguments: [String]) -> String? {
        guard let index = arguments.firstIndex(of: argument),
              let path = arguments[safe: index + 1]
        else { return nil }
        return path
    }

    static func run(writingTo path: String) async {
        setImageDirectory((path as NSString).deletingLastPathComponent)

        var report = ["# 캡처 경로 자가 진단", ""]
        report.append("화면 기록 권한: \(PermissionGate.hasScreenRecording ? "있음" : "없음")")
        report.append("WindowServer 직접 캡처 가능: \(WindowServerCapture.isAvailable ? "예" : "아니오")")
        report.append("")

        let content = try? await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: false)
        report.append("ScreenCaptureKit 조회: \(content == nil ? "실패" : "성공 (창 \(content!.windows.count)개)")")
        report.append("")

        report.append(contentsOf: checkSystemContracts())
        report.append(contentsOf: measureWindowListCost())
        report.append(contentsOf: measureHandleLiveness())

        for app in AccessibilitySource.switchableApplications() {
            report.append(contentsOf: await describe(app, content: content))
        }

        report.append(contentsOf: await compareCaptureConcurrency())

        report.append(contentsOf: await runStoreEndToEnd())
        report.append(contentsOf: dumpRawWindows())

        try? report.joined(separator: "\n").write(toFile: path, atomically: true, encoding: .utf8)
    }

    // MARK: - 손잡이 생사와 재획득

    /// 목록이 들고 있는 손잡이가 아직 살아 있는지, 죽었다면 다시 찾는 데 얼마나 드는지.
    ///
    /// 앱이 창은 그대로 둔 채 손접근성 노드만 다시 만들면 우리 손잡이가 죽는다. 그때
    /// `WindowActivator.raise`가 창 번호로 다시 찾아 쥐는데, **다시 쥔 것을 목록에 돌려놓지는
    /// 않는다.** 그래서 같은 창을 다시 고르면 또 죽은 손잡이로 시작한다.
    ///
    /// 돌려놓을 값어치가 있는지는 두 값이 가른다 — **죽은 손잡이가 얼마나 흔한가**와
    /// **다시 찾는 데 얼마나 드는가**. 흔하지 않고 값싸면 지금대로 두는 것이 맞고,
    /// 흔하거나 비싸면 목록까지 고쳐야 한다.
    private static func measureHandleLiveness() -> [String] {
        var lines = ["## 손잡이 생사와 재획득 비용", ""]

        let snapshot = WindowServerSnapshot()
        var alive = 0, dead = 0, busy = 0
        var refetchCosts: [Double] = []
        var refetchFailures = 0
        var deadDetails: [String] = []

        for app in AccessibilitySource.switchableApplications() {
            for window in AccessibilitySource.entries(for: app, snapshot: snapshot) {
                guard let handle = window.handle, let windowID = window.windowID else { continue }

                switch AX.liveness(handle.element) {
                case .success: alive += 1
                case .cannotComplete: busy += 1
                default:
                    dead += 1
                    deadDetails.append("\(window.ownerName) 창 \(windowID)")
                }

                // 죽었든 아니든 재획득 비용은 같은 경로다. 표본을 넓게 얻으려고 모두 잰다.
                let started = ProcessInfo.processInfo.systemUptime
                let fresh = WindowIdentity.element(for: windowID, ofPID: window.ownerPID)
                refetchCosts.append((ProcessInfo.processInfo.systemUptime - started) * 1000)
                if fresh == nil { refetchFailures += 1 }
            }
        }

        guard !refetchCosts.isEmpty else {
            lines.append("  손잡이를 가진 창이 없어 잴 수 없음")
            lines.append("")
            return lines
        }

        refetchCosts.sort()
        let total = refetchCosts.reduce(0, +)
        lines.append("  손잡이 \(alive + dead + busy)개 — 살아 있음 \(alive) · 죽음 \(dead) · 앱이 바쁨 \(busy)")
        for detail in deadDetails {
            lines.append("    [죽음] \(detail)")
        }
        lines.append(
            "  재획득 비용  중앙값 \(format(refetchCosts[refetchCosts.count / 2]))ms"
                + " / 최소 \(format(refetchCosts.first ?? 0))"
                + " / 최대 \(format(refetchCosts.last ?? 0))"
                + " / 합 \(format(total))ms"
        )
        lines.append("  재획득 실패 \(refetchFailures)개 — 창 번호로도 못 찾은 것")
        lines.append("")
        return lines
    }

    /// 우리가 **기대하는 시스템 동작**이 실제로 그런지 확인한다.
    ///
    /// 이 앱의 판정은 전부 시스템 API가 무엇을 돌려주느냐에 기대고 있는데, 그 API들은 이름만으로
    /// 짐작한 것과 다르게 동작하는 경우가 잦다. 실제로 `optionIncludingWindow`에는 화면 필터가
    /// 숨어 있어서 최소화한 창을 "사라졌다"고 답했고, 그 앱의 다른 창이 앞에 있으면 전환이 통째로
    /// 건너뛰어졌다. 짐작이 아니라 **지금 이 기계에서 확인**해야 하는 이유다.
    ///
    /// 여기서 실패가 나오면 시스템이 바뀐 것이므로, 그 API에 기댄 판정을 다시 봐야 한다.
    private static func checkSystemContracts() -> [String] {
        var lines = ["## 시스템 동작 확인", ""]

        // **판정을 여기서 다시 만들지 않는다.** 문턱을 손으로 적어 두면 `WindowSelection`을
        // 고쳤을 때 진단만 옛 값으로 검사해 "통과"가 거짓이 된다 — 규칙 7번의 근거가 무너진다.
        let options: CGWindowListOption = [.optionAll, .excludeDesktopElements]
        let entries = (CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]]) ?? []
        let normal = entries
            .compactMap(RawWindow.init(entry:))
            .filter {
                $0.layer == WindowServerSnapshot.normalWindowLayer
                    && WindowSelection.isPresentable(frame: $0.bounds)
            }
        let onScreen = normal.filter(\.isOnScreen)
        let offScreen = normal.filter { !$0.isOnScreen }

        // 계약 넷을 한 화면으로 검사한다. 판정마다 다시 훑으면 그 사이 창이 바뀌어, 시스템이
        // 아니라 타이밍 때문에 실패가 뜬다.
        let snapshot = WindowServerSnapshot()

        lines.append(check(
            "화면에 있는 창을 존재한다고 답한다",
            onScreen.map(\.windowID).allSatisfy(snapshot.exists),
            skipped: onScreen.isEmpty
        ))
        // 이번 버그가 난 자리. 최소화·숨김 창을 놓치면 전환이 건너뛰어진다.
        lines.append(check(
            "화면 밖(최소화·숨김) 창도 존재한다고 답한다",
            offScreen.map(\.windowID).allSatisfy(snapshot.exists),
            skipped: offScreen.isEmpty
        ))
        lines.append(check(
            "화면 밖 창을 맨 앞이라고 하지 않는다",
            !offScreen.map(\.windowID).contains(where: snapshot.isFrontmost),
            skipped: offScreen.isEmpty
        ))
        lines.append(check(
            "맨 앞이라고 답하는 창은 많아야 하나다",
            normal.map(\.windowID).filter(snapshot.isFrontmost).count <= 1,
            skipped: normal.isEmpty
        ))

        lines.append("")
        return lines
    }

    private static func check(_ name: String, _ passed: Bool, skipped: Bool) -> String {
        guard !skipped else { return "  [건너뜀] \(name) — 해당하는 창이 없음" }
        return "  [\(passed ? "통과" : "실패")] \(name)"
    }

    // MARK: - 창 목록 조회 비용

    /// 시스템 창 목록 조회 한 번이 얼마나 드는지.
    ///
    /// 이 앱의 판정은 거의 전부 이 조회 위에 있다. `hasArrived` 한 번이 최대 3회를 부르고,
    /// 미리보기는 50ms마다 자리를 다시 묻는다. 1회 비용에 따라 **초당 수십 회**가 되므로
    /// 주기를 만지기 전에 이 값을 본다. 비교 기준은 alt-tab-macos가 SLS 배치 쿼리로 재 둔
    /// 0.084ms다(`docs/alt-tab-macos-gaps.md`).
    private static func measureWindowListCost() -> [String] {
        var lines = ["## 창 목록 조회 비용", ""]

        let all = measureCost {
            let options: CGWindowListOption = [.optionAll, .excludeDesktopElements]
            return (CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]])?.count ?? 0
        }
        let onScreen = measureCost {
            let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
            return (CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]])?.count ?? 0
        }

        lines.append("  \(costSampleCount)회씩 재어 중앙값 / 최소 / 최대 (ms)")
        lines.append("  optionAll           \(all.description)")
        lines.append("  optionOnScreenOnly  \(onScreen.description)")

        // 스냅샷 하나는 두 조회를 모두 하므로 합이 곧 그 비용이다.
        let snapshotCost = all.median + onScreen.median
        let perSecond = 1000 / pollIntervalForProjection * snapshotCost
        lines.append("")
        lines.append("  스냅샷 하나(둘 합)   \(format(snapshotCost))ms — alt-tab의 SLS 배치 쿼리는 0.084ms")
        lines.append(
            "  \(format(pollIntervalForProjection))ms 주기 루프 하나 = 초당 \(format(perSecond))ms"
                + " (\(format(perSecond / 10))%)"
        )
        lines.append("  회차당 실제 조회 횟수는 `회차 끝` 로그로 따로 잰다")
        lines.append("")
        return lines
    }

    private struct Cost {
        let median: Double
        let minimum: Double
        let maximum: Double
        let windowCount: Int

        var description: String {
            "\(format(median)) / \(format(minimum)) / \(format(maximum))   창 \(windowCount)개"
        }
    }

    /// 같은 호출을 여러 번 돌려 흔들림까지 본다. 한 번만 재면 그때의 시스템 상태에 좌우된다.
    ///
    /// - Parameter body: 잴 호출. 조회된 창 수를 돌려주면 비용이 창 수에 비례하는지 볼 수 있고,
    ///   결과를 쓰므로 최적화로 호출이 통째로 사라지지도 않는다.
    private static func measureCost(_ body: () -> Int) -> Cost {
        var timings: [Double] = []
        var windowCount = 0

        for _ in 0..<costSampleCount {
            let started = ProcessInfo.processInfo.systemUptime
            windowCount = body()
            timings.append((ProcessInfo.processInfo.systemUptime - started) * 1000)
        }
        timings.sort()

        return Cost(
            median: timings[timings.count / 2],
            minimum: timings.first ?? 0,
            maximum: timings.last ?? 0,
            windowCount: windowCount
        )
    }

    /// `Cost`가 스스로 문자열을 만들 수 있도록 액터 밖에 둔다. 숫자 서식일 뿐 상태가 없다.
    nonisolated private static func format(_ milliseconds: Double) -> String {
        String(format: "%.3f", milliseconds)
    }

    // MARK: - 동시 캡처

    /// 창 여러 장을 동시에 찍어도 되는가.
    ///
    /// 지금은 한 장씩 순서대로 찍는다. 한 장에 10~30ms이므로 창이 10개면 그 시간이 그대로
    /// 쌓인다. 동시에 찍으면 줄겠지만 `CGSHWCaptureWindowList`는 비공개 API라 동시 호출이
    /// 안전한지 알 수 없다 — 규칙 4대로 재고 나서 쓴다.
    ///
    /// **순차와 동시가 같은 결과를 내야 쓸 수 있다.** 하나라도 실패하거나 크기가 달라지면 접는다.
    private static func compareCaptureConcurrency() async -> [String] {
        var lines = ["## 동시 캡처 안전성", ""]

        let targets = Array(AccessibilitySource.allWindows().compactMap(\.windowID).prefix(concurrentCaptureWidth))
        guard targets.count > 1 else {
            lines.append("  창이 부족해 비교할 수 없음")
            lines.append("")
            return lines
        }

        let sequentialStarted = ProcessInfo.processInfo.systemUptime
        let sequential = targets.map { WindowServerCapture.image(of: $0) }
        let sequentialMs = (ProcessInfo.processInfo.systemUptime - sequentialStarted) * 1000

        let concurrentStarted = ProcessInfo.processInfo.systemUptime
        let concurrent = await captureConcurrently(targets)
        let concurrentMs = (ProcessInfo.processInfo.systemUptime - concurrentStarted) * 1000

        lines.append("  창 \(targets.count)개를 순차 / 동시로 찍어 비교")
        lines.append("  순차  \(describe(sequential)) \(String(format: "%.0f", sequentialMs))ms")
        lines.append("  동시  \(describe(concurrent)) \(String(format: "%.0f", concurrentMs))ms")

        let matches = zip(sequential, concurrent).allSatisfy(isSameCapture)
        lines.append("  두 결과가 같은가: \(matches ? "예 ○" : "아니오 ✗")")
        lines.append("")
        return lines
    }

    private static func captureConcurrently(_ windowIDs: [CGWindowID]) async -> [CGImage?] {
        await withTaskGroup(of: (offset: Int, image: CGImage?).self) { group in
            for (offset, windowID) in windowIDs.enumerated() {
                group.addTask { (offset, WindowServerCapture.image(of: windowID)) }
            }

            var images = [CGImage?](repeating: nil, count: windowIDs.count)
            for await result in group {
                images[result.offset] = result.image
            }
            return images
        }
    }

    private static func describe(_ images: [CGImage?]) -> String {
        let succeeded = images.compactMap { $0 }
        let withContent = succeeded.filter(CaptureQuality.hasContent).count
        return "\(succeeded.count)/\(images.count) 성공, 내용 있음 \(withContent)개,"
    }

    /// 같은 창을 두 방식으로 찍은 결과가 같은가. 크기와 내용 유무까지 본다.
    private static func isSameCapture(_ left: CGImage?, _ right: CGImage?) -> Bool {
        guard let left, let right else { return (left == nil) == (right == nil) }

        return left.width == right.width
            && left.height == right.height
            && CaptureQuality.hasContent(left) == CaptureQuality.hasContent(right)
    }

    /// 스위처가 실제로 쓰는 경로를 그대로 돌려 본다.
    ///
    /// 개별 API가 되는 것과 앱이 쓰는 흐름이 되는 것은 다르다. 목록을 만드는 방식까지 같게 두고
    /// `ThumbnailStore`에 맡겨, 사용자가 보게 될 결과를 그대로 확인한다.
    private static func runStoreEndToEnd() async -> [String] {
        let snapshot = WindowServerSnapshot()
        let windows = AccessibilitySource.switchableApplications()
            .flatMap { AccessibilitySource.entries(for: $0, snapshot: snapshot) }

        let store = ThumbnailStore()
        let started = ProcessInfo.processInfo.systemUptime
        store.load(windows: windows) { _ in }
        try? await Task.sleep(for: .seconds(3))
        let elapsed = (ProcessInfo.processInfo.systemUptime - started) * 1000

        var lines = ["## 스위처 경로 그대로 (ThumbnailStore)", ""]
        lines.append("  창 \(windows.count)개, \(String(format: "%.0f", elapsed))ms 대기 후 확인")
        for window in windows {
            let capture = store.cached(for: window)
            let size = capture.map { "\($0.image.width)x\($0.image.height)" } ?? "없음"
            lines.append("  \(window.ownerName) [\(window.windowID.map(String.init) ?? "창ID없음")] → \(size)")
        }

        lines.append("")
        return lines
    }

    /// 그 앱에 손접근성으로 창을 물어보는 데 걸리는 시간과, 탭 그룹을 쓰는지.
    ///
    /// **AX는 상대 앱이 바쁘면 블록되는 IPC다.** 우리는 이 호출을 메인 스레드에서 하고 상한이
    /// 1초이므로, 느린 앱 하나가 스위처 전체를 그만큼 멈춰 세울 수 있다. 실제로 얼마나 걸리는지
    /// 앱마다 재 둔다 — 눈에 띄게 느린 앱이 있으면 메인 밖으로 뺄 근거가 된다.
    ///
    /// 탭 그룹은 별개 이야기다. Safari·터미널의 탭은 창처럼 다뤄져야 할 때가 있는데 우리에겐
    /// 탭 개념이 없다. AX 창 수와 우리 목록 수가 얼마나 어긋나는지가 그 판단의 출발점이다.
    private static func describeAccessibility(of app: NSRunningApplication) -> String {
        let started = ProcessInfo.processInfo.systemUptime
        let windows = AccessibilitySource.windows(of: app)
        let elapsed = (ProcessInfo.processInfo.systemUptime - started) * 1000

        let appElement = AXUIElementCreateApplication(app.processIdentifier)
        let rawWindows: [AXUIElement] = AX.attribute(appElement, kAXWindowsAttribute) ?? []
        let hasTabGroup = rawWindows.contains { window in
            let children: [AXUIElement] = AX.attribute(window, kAXChildrenAttribute) ?? []
            return children.contains { AX.attribute($0, kAXRoleAttribute) == "AXTabGroup" }
        }

        return "AX 창 조회 \(String(format: "%.1f", elapsed))ms — 원본 \(rawWindows.count) → 대상 "
            + "\(windows.count)\(hasTabGroup ? " · 탭그룹 있음" : "")"
    }

    private static func describe(_ app: NSRunningApplication, content: SCShareableContent?) async -> [String] {
        let pid = app.processIdentifier
        let name = app.localizedName ?? "?"
        let serverWindows = WindowServerSnapshot().windows(of: app)
        let sckWindows = content?.windows.filter { $0.owningApplication?.processID == pid } ?? []

        var lines = ["## \(name) (pid \(pid))"]
        lines.append("  \(describeAccessibility(of: app))")
        lines.append("  CGWindowList 실창 \(serverWindows.count)개 / SCK \(sckWindows.count)개")

        guard !serverWindows.isEmpty else {
            lines.append("  → 열린 창 없음")
            lines.append("")
            return lines
        }

        for window in serverWindows {
            guard let windowID = window.windowID else { continue }
            let inSCK = sckWindows.contains { $0.windowID == windowID }

            let started = ProcessInfo.processInfo.systemUptime
            let image = WindowServerCapture.image(of: windowID)
            let elapsed = (ProcessInfo.processInfo.systemUptime - started) * 1000
            let viaSCK = await describeSCK(windowID: windowID, in: sckWindows)

            lines.append(
                "  창 \(windowID) \(Int(window.frame.width))x\(Int(window.frame.height))"
                    + " | SCK목록 \(inSCK ? "○" : "✗")"
                    + " | SCK캡처 \(viaSCK)"
                    + " | 직접캡처 \(describeSize(image)) (\(String(format: "%.1f", elapsed))ms)"
            )
            if let image { save(image, named: "\(name)-\(windowID)") }
        }
        lines.append("")
        return lines
    }

    private static func describeSCK(windowID: CGWindowID, in windows: [SCWindow]) async -> String {
        guard let target = windows.first(where: { $0.windowID == windowID }) else { return "대상없음" }

        let configuration = SCStreamConfiguration()
        configuration.width = Int(target.frame.width)
        configuration.height = Int(target.frame.height)
        let filter = SCContentFilter(desktopIndependentWindow: target)
        let image = try? await SCScreenshotManager.captureImage(
            contentFilter: filter,
            configuration: configuration
        )
        return describeSize(image)
    }

    /// 걸러내기 전의 원본 창 목록.
    ///
    /// 우리가 "창이 없다"고 판단한 앱에 정말 아무것도 없는지, 아니면 남아 있는데 우리 필터가
    /// 떨어뜨린 것인지 가른다. 필터를 의심하려면 필터를 거치지 않은 자료가 있어야 한다.
    private static func dumpRawWindows() -> [String] {
        var lines = ["## 걸러내기 전 원본 창 목록 (스위처가 창을 못 찾은 앱)", ""]

        // 스위처가 실제로 쓰는 기준과 같아야 한다. "화면에 보이는가"로 가르면 Claude처럼
        // 창을 내려 둔 앱까지 섞여 들어와 판정이 흐려진다.
        let snapshot = WindowServerSnapshot()
        let windowless = AccessibilitySource.switchableApplications().filter {
            AccessibilitySource.entries(for: $0, snapshot: snapshot).allSatisfy { $0.windowID == nil }
        }
        guard !windowless.isEmpty else {
            lines.append("  창 없는 앱이 없음")
            return lines
        }

        let options: CGWindowListOption = [.optionAll]
        let raw = (CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]]) ?? []

        for app in windowless {
            let pid = app.processIdentifier
            lines.append("### \(app.localizedName ?? "?") (pid \(pid))")
            for entry in raw where entry[kCGWindowOwnerPID as String] as? pid_t == pid {
                lines.append("  " + describeRaw(entry))
            }
            lines.append("")
        }
        return lines
    }

    private static func describeRaw(_ entry: [String: Any]) -> String {
        let id = entry[kCGWindowNumber as String] as? CGWindowID ?? 0
        let layer = entry[kCGWindowLayer as String] as? Int ?? -999
        let alpha = entry[kCGWindowAlpha as String] as? Double ?? -1
        let onScreen = entry[kCGWindowIsOnscreen as String] as? Bool ?? false
        let bounds = entry[kCGWindowBounds as String] as? [String: CGFloat] ?? [:]
        let title = entry[kCGWindowName as String] as? String ?? ""
        let size = "\(Int(bounds["Width"] ?? 0))x\(Int(bounds["Height"] ?? 0))"
        let captured = describeSize(WindowServerCapture.image(of: id))

        return "id=\(id) layer=\(layer) alpha=\(alpha) 화면=\(onScreen ? "○" : "✗")"
            + " \(size) 캡처=\(captured) \"\(title)\""
    }

    private static func describeSize(_ image: CGImage?) -> String {
        guard let image else { return "실패" }
        return "\(image.width)x\(image.height)"
    }

    /// 가려진 창이 제대로 담겼는지는 숫자로 알 수 없다. 눈으로 볼 수 있게 파일로 남긴다.
    private static var imageDirectory: String?

    static func setImageDirectory(_ path: String) {
        imageDirectory = path
    }

    private static func save(_ image: CGImage, named name: String) {
        guard let imageDirectory else { return }
        let representation = NSBitmapImageRep(cgImage: image)
        guard let data = representation.representation(using: .png, properties: [:]) else { return }
        try? data.write(to: URL(fileURLWithPath: "\(imageDirectory)/\(name).png"))
    }
}

import AppKit
import Foundation

public enum AppInfo {
    public static let bundleIdentifier = "com.local.altteb"
    public static let displayName = "AltTeb"

    /// 새 버전을 물을 GitHub 저장소. `owner/repo` 형식이다.
    ///
    /// **비어 있으면 업데이트 확인을 아예 시도하지 않는다.** 배포처가 없는데 확인을 돌리면
    /// 켜도 아무 일이 없는 스위치가 되고, 그런 스위치는 안내가 아니라 거짓말이다. 배포처가
    /// 정해지면 여기 한 줄만 채우면 그때부터 동작한다.
    public static let repository = "gkstmdgjs/gkstmdgjs-alt-tab"

    public static var hasRepository: Bool { !repository.isEmpty }

    /// .app 번들 없이 실행 파일만 직접 실행하는 경우를 위한 대체값
    private static let unknownVersion = "dev"

    public static var shortVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? unknownVersion
    }

    public static var buildNumber: String {
        Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? unknownVersion
    }

    public static var versionDescription: String {
        "\(shortVersion) (\(buildNumber))"
    }

    /// 앱 아이콘. **Dock·Finder가 그리는 것과 같은 그림이다.**
    ///
    /// 번들의 `.icns`를 직접 읽으면 안 된다. macOS는 앱 아이콘에 **둥근 마스크와 그림자를
    /// 자동으로 씌우므로**(`docs/verified-system-behaviors.md`), 파일을 그대로 읽으면 Dock과
    /// 다른 그림이 나온다 — 우리 원본은 정사각형 흰 배경이라 차이가 그대로 드러났다.
    ///
    /// `NSApp.applicationIconImage`도 쓰지 않는다. 그쪽은 마스크 이전의 원본에 가깝고, 앱이
    /// 자기 아이콘을 갈아 끼우면 그것을 따라가 **표시하는 자리마다 답이 달라진다.**
    /// 여기 하나로 모아 두면 "앱 아이콘이 무엇인가"에 답하는 곳이 하나다(규칙 2번).
    public static var icon: NSImage {
        NSWorkspace.shared.icon(forFile: Bundle.main.bundlePath)
    }

    /// **다른 앱**의 아이콘. 위의 `icon`은 이 앱 자신이고, 이쪽은 pid로 찾는다.
    ///
    /// 돌려받은 이미지의 `size`를 호출부가 직접 바꾸면 안 된다 — `NSRunningApplication.icon`이
    /// 공유 인스턴스를 줄 수 있어 한 곳에서 크기를 바꾸면 **다른 곳의 그림까지 따라 바뀐다.**
    /// 크기가 필요하면 `size:`로 넘겨 복사본에 적용받는다.
    public static func icon(ofPID pid: pid_t, size: CGFloat? = nil) -> NSImage? {
        guard let icon = NSRunningApplication(processIdentifier: pid)?.icon else { return nil }
        guard let size, let resized = icon.copy() as? NSImage else { return icon }

        resized.size = NSSize(width: size, height: size)
        return resized
    }
}

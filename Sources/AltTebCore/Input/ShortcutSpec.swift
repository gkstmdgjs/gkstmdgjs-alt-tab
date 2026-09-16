import Carbon
import CoreGraphics

enum KeyCode {
    static let tab: CGKeyCode = 48
    static let escape: CGKeyCode = 53
    /// 아직 쓰지 않는다. 트리거 키가 Tab으로 고정되어 있어서인데, 그것을 열어 주는 것이
    /// `docs/alt-tab-macos-gaps.md`의 **16번 격차**이고 거기 예시가 `⌥+\``다. 그때 쓸 자리라
    /// 남겨 둔다.
    static let graveAccent: CGKeyCode = 50
}

/// "모디파이어를 누른 채 트리거 키를 반복해서 누른다"는 형태의 단축키.
///
/// 모디파이어를 **떼는** 순간이 선택 확정이므로, 일반 단축키와 달리 유지 모디파이어와
/// 트리거 키를 분리해서 다룬다.
public struct ShortcutSpec: Sendable, Equatable {
    /// 스위처가 열려 있는 동안 계속 눌려 있어야 하는 키.
    public let holdModifiers: CGEventFlags
    /// 다음 항목으로 넘어가는 키.
    public let triggerKey: CGKeyCode

    /// CGEventFlags에는 device-dependent 비트나 caps lock 같은 잡음이 섞여 들어온다.
    /// 비교 전에 실제로 의미 있는 비트만 남긴다.
    static let comparableModifiers: CGEventFlags = [
        .maskCommand, .maskAlternate, .maskShift, .maskControl,
    ]

    func isHoldSatisfied(by flags: CGEventFlags) -> Bool {
        flags.intersection(Self.comparableModifiers).contains(holdModifiers)
    }

    static func carbonModifiers(from flags: CGEventFlags) -> UInt32 {
        var modifiers: UInt32 = 0
        if flags.contains(.maskAlternate) { modifiers |= UInt32(optionKey) }
        if flags.contains(.maskCommand) { modifiers |= UInt32(cmdKey) }
        if flags.contains(.maskControl) { modifiers |= UInt32(controlKey) }
        if flags.contains(.maskShift) { modifiers |= UInt32(shiftKey) }
        return modifiers
    }
}

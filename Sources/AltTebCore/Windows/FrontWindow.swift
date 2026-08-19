import ApplicationServices
import CoreGraphics
import Darwin

/// 앱 전체가 아니라 **창 하나만** 앞으로 세운다.
///
/// macOS는 앱을 활성화하면 그 앱의 창을 한 덩어리로 끌어올린다. 창이 여러 개인 앱에서 하나를
/// 골랐을 때 나머지까지 딸려 나오는 이유가 이것이고, 손접근성의 `kAXFrontmostAttribute`도
/// 결국 앱 활성화라 같은 결과가 된다. 공개 API에는 이 묶음을 끊는 수단이 없다.
///
/// - Warning: **이 호출의 반환값을 성공 판정에 쓰면 안 된다.** 이미 닫힌 창이나 최소화된 창을
///   지목해도 0(성공)을 돌려주면서 프로세스만 앞으로 세운다. 예전에 반환값을 믿었다가 창이
///   올라오지 않는데도 "됐다"고 판정해 연쇄 문제를 냈다. 호출부(`WindowActivator`)는 화면
///   상태를 다시 읽어 판정하고, 안 됐으면 다음 수단으로 내려간다.
///
/// SkyLight의 비공개 심볼을 **dlsym으로 찾아** 쓴다. 링크 시점에 묶지 않으므로 향후 macOS에서
/// 심볼이 사라져도 앱이 죽지 않고 `false`를 돌려주며, 호출부는 앱 단위 활성화로 되돌아간다.
enum FrontWindow {
    /// 프로세스와 **지정한 창 하나**를 함께 앞으로 세우는 모드.
    ///
    /// 창을 전부 올리는 `0x100`, 창 없이 프로세스만 세우는 `0x400`과 나란한 값이다. 우리가
    /// `0x100`을 쓰지 않는 것이 나머지 창이 딸려 나오지 않는 이유다. 사용자가 직접 누른 전환으로
    /// 표시되므로 그 창이 다른 Space에 있으면 macOS가 그 Space로 넘어가는 것까지 처리한다.
    private static let userGeneratedMode: UInt32 = 0x200

    /// 심볼을 찾아 호출까지 마쳤는지. **창이 올라왔다는 뜻이 아니다.**
    @discardableResult
    static func raise(_ windowID: CGWindowID, ofPID pid: pid_t) -> Bool {
        guard let processForPID, let setFrontProcess else { return false }

        var psn = ProcessSerialNumber()
        guard processForPID(pid, &psn) == noErr else {
            Log.switcher.debug("PSN 조회 실패 — pid \(pid, privacy: .public)")
            return false
        }

        let result = setFrontProcess(&psn, windowID, userGeneratedMode)
        makeKeyWindow(windowID, of: psn)
        return result == .success
    }

    /// 앞으로 세우는 것과 **입력을 받는 창이 되는 것**은 별개다.
    /// 이 이벤트를 보내지 않으면 창은 올라오지만 커서가 깜빡이지 않는다.
    ///
    /// 창 바깥을 겨냥한 합성 클릭을 보내 창 내용은 건드리지 않고 key 상태만 넘긴다.
    private static func makeKeyWindow(_ windowID: CGWindowID, of processSerialNumber: ProcessSerialNumber) {
        guard let postEventRecord else { return }

        var psn = processSerialNumber
        var record = KeyWindowEvent.record(for: windowID)

        for eventType in KeyWindowEvent.clickSequence {
            record[KeyWindowEvent.eventTypeOffset] = eventType
            record.withUnsafeMutableBytes { buffer in
                guard let base = buffer.baseAddress else { return }
                _ = postEventRecord(&psn, base)
            }
        }
    }

    // MARK: - 비공개 심볼

    private typealias ProcessForPIDFunction =
        @convention(c) (pid_t, UnsafeMutablePointer<ProcessSerialNumber>) -> OSStatus
    private typealias SetFrontProcessFunction =
        @convention(c) (UnsafeMutablePointer<ProcessSerialNumber>, CGWindowID, UInt32) -> CGError
    private typealias PostEventRecordFunction =
        @convention(c) (UnsafeMutablePointer<ProcessSerialNumber>, UnsafeMutableRawPointer) -> CGError

    /// PSN은 SkyLight가 프로세스를 가리키는 방식이다. pid로부터 얻는 공개 경로가 없다.
    private static let processForPID: ProcessForPIDFunction? = symbol("GetProcessForPID")
    private static let setFrontProcess: SetFrontProcessFunction? = symbol("_SLPSSetFrontProcessWithOptions")
    private static let postEventRecord: PostEventRecordFunction? = symbol("SLPSPostEventRecordTo")

    private static func symbol<Function>(_ name: String) -> Function? {
        // RTLD_DEFAULT: 이미 로드된 이미지 전체에서 심볼을 찾는다.
        let rtldDefault = UnsafeMutableRawPointer(bitPattern: -2)
        guard let address = dlsym(rtldDefault, name) else {
            Log.windows.error("\(name, privacy: .public) 심볼 없음 — 창 하나만 올릴 수 없습니다")
            return nil
        }
        return unsafeBitCast(address, to: Function.self)
    }
}

/// `SLPSPostEventRecordTo`에 넘기는 이벤트 레코드의 바이트 배치.
///
/// 공개 문서가 없는 구조라 자리값을 이름으로 남겨 둔다. 배치는 Hammerspoon이 밝혀낸 것을 따른다.
/// <https://github.com/Hammerspoon/hammerspoon/issues/370>
enum KeyWindowEvent {
    /// **레코드보다 크게 잡는다.** macOS 14.7.4부터 WindowServer의 `CGSEncodeEventRecord`가
    /// 선언한 길이 너머를 읽어, 딱 맞게 잡으면 힙의 쓰레기 값을 읽고 SIGABRT로 죽는다.
    /// 0으로 채운 여유를 두면 그 읽기가 안전해진다. alt-tab-macos와 yabai도 같은 0x100을 잡는다.
    /// <https://github.com/karinushka/paneru/issues/123>
    static let bufferSize = 0x100
    /// 레코드가 스스로 밝히는 길이. **버퍼를 넓혀도 이 값은 그대로 0xF8이어야** WindowServer가
    /// 파싱하는 이벤트가 전과 같다.
    static let recordLength: UInt8 = 0xF8
    /// 레코드 전체 길이를 스스로 담는 자리.
    static let lengthOffset = 0x04
    /// 마우스 이벤트 종류가 들어가는 자리. 호출부가 눌렀다 떼며 두 번 바꿔 넣는다.
    static let eventTypeOffset = 0x08
    static let leftMouseDown: UInt8 = 0x01
    static let leftMouseUp: UInt8 = 0x02
    /// 눌렀다 떼는 순서를 지켜야 key window가 넘어간다.
    static let clickSequence: [UInt8] = [leftMouseDown, leftMouseUp]

    /// 클릭 좌표가 들어가는 자리.
    static let locationOffset = 0x20
    /// 창 바깥의 한 점. 여기를 찍어야 창 내용의 버튼이나 링크가 눌리지 않는다.
    static let location = CGPoint(x: -1, y: -1)

    /// 이 레코드가 창을 가리킨다는 표시.
    static let kindOffset = 0x3A
    static let kind: UInt8 = 0x10
    static let windowIDOffset = 0x3C

    static func record(for windowID: CGWindowID) -> [UInt8] {
        var record = [UInt8](repeating: 0, count: bufferSize)
        record[lengthOffset] = recordLength
        record[kindOffset] = kind
        write(location, at: locationOffset, into: &record)
        write(windowID, at: windowIDOffset, into: &record)
        return record
    }

    private static func write<Value>(_ value: Value, at offset: Int, into record: inout [UInt8]) {
        withUnsafeBytes(of: value) { bytes in
            record.replaceSubrange(offset..<(offset + bytes.count), with: bytes)
        }
    }
}

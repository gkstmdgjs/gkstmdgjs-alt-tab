import AltTebCore
import AppKit

// @main 대신 명시적 부트스트랩을 쓴다. 스위처 오버레이는 Dock 아이콘 없이
// 백그라운드에서만 동작해야 하므로 run() 이전에 activationPolicy를 확정해야 한다.
let application = NSApplication.shared
let delegate = AppDelegate()

application.delegate = delegate
application.setActivationPolicy(.accessory)
application.run()

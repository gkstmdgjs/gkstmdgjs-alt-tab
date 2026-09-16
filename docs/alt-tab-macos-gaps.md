# alt-tab-macos 기준선

<https://github.com/lwouis/alt-tab-macos> (Swift 232파일 · 다운로드 7.4M)를 **이 프로젝트의 참고 구현**으로 삼는다. 같은 문제를 훨씬 큰 표본에서 오래 풀어 온 코드라, 우리가 겪는 문제를 그쪽은 대개 이미 겪고 결론을 내 두었다.

**쓰는 법**

1. 새 문제를 만나면 alt-tab이 그 자리를 어떻게 처리하는지 먼저 본다. 대개 이유가 주석과 이슈 번호로 남아 있다.
2. 그 결론이 이 프로젝트의 판단과 어긋나면 **어느 쪽이 이 프로젝트에 맞는지 판단하고 그 판단을 여기 적는다.** 무작정 따르지도, 무시하지도 않는다.
3. 도입하기로 하면 **먼저 잰다**(규칙 7번). 잰 값은 `docs/verified-system-behaviors.md`로 간다.

이 문서는 **할 일 목록이 아니라 격차·판단 기록이다.** 우리가 의도적으로 다르게 한 것도 함께 적어, 다음 사람이 "왜 저쪽을 안 따랐지"를 다시 묻지 않게 한다.

조사 시점: 2026년 8월. master 브랜치. 받아 본 소스는 `src/` 전체 트리와 주요 파일 60여 개(설정창 계열 8개 포함).

---

## 우선순위

| | 격차 | 잰 값 | 상태 |
|---|---|---|---|
| 1 | 죽은 AX 핸들을 되살리지 않는다 | 코드로 확인 | **메움** |
| 2 | 창 목록을 회차마다 수십 번 다시 훑는다 | 조회 1회 3.14ms | **메움** |
| 4 | 썸네일을 한 장씩 순서대로 찍는다 | 동시 안전, 2.5배 | **메움** |
| 11 | 유령 창을 목록에서 걸러내지 않는다 | 캡처 `실패`로 확인 | **미리보기는 메움** |
| 9 | 잰 것을 테스트로 굳히지 않는다 | 코퍼스 10건 | **메움** |
| 3 | 손접근성 호출이 메인 스레드를 막는다 | 전체 스캔 255ms · DBeaver 136ms | 남음(보류) |
| 8 | 활성화 직후의 MRU가 어긋날 수 있다 | 미측정 | 남음 |
| 7 | 탭을 창으로 보지 않는다 | 자가 진단이 매번 표시 | 남음 |
| 10 | 정렬에 버킷이 없다 | — | 남음(작음) |
| 12 | 설정이 저장되지 않아도 알아채지 못한다 | 미측정 | 남음 |
| 13 | 설정을 초기화할 길이 없다 | — | 남음(작음) |
| 14 | 설정 마이그레이션이 없다 | — | 남음(아직 불필요) |
| 15 | 백그라운드 캡처를 끌 수 없다 | 미측정 | 남음 |
| 16 | 트리거 키가 Tab 고정이다 | — | 남음(작음) |
| 5 | 창 상태 변화를 앱이 알려줄 때만 안다 | 구독 코드 0건(코드로 확인) | 남음(큼) |
| 6 | Space 개념이 없다 | AX가 전체 화면 창을 빠뜨림(1표본) | 남음(큼) |

측정값은 `docs/verified-system-behaviors.md`에 있고, `--selftest`가 돌 때마다 다시 잰다.

**메운 것들의 요지** — 2번은 성능이 아니라 정확성 문제였다. 조회가 3ms인데 25ms마다 두 번씩 부르니 메인 스레드가 포화됐고, 그 탓에 주기가 밀려 창이 뜨는 순간을 놓쳤다. 스냅샷을 지연 조회로 바꿔 판정 한 묶음이 나눠 쓰게 했다.

3번은 재 보니 **핫 패스가 아니었다.** 스위처를 열 때는 스캔하지 않고 시작·2초 뒤·수동 새로고침에만 돈다. 그래서 넓은 async 파급을 감수할 값이 아직 없다고 보고 미뤘다.

**따르지 않기로 한 것** — 미리보기를 위해 창을 미리 여는 기능은 alt-tab에 없고, 우리는 만들었다가 **걷어냈다**(아래 "따르기로 한 판단" 참고).

---

## 1. 죽은 AX 핸들을 되살리지 않는다

앱이 창을 그대로 둔 채 **그 창의 손접근성 노드만 조용히 다시 만드는 경우가 있다.** 그러면 우리가 들고 있던 `AXUIElement`는 죽고, `kAXRaiseAction`은 `.invalidUIElement`를 돌려준다.

alt-tab은 그때 창 번호로 element를 다시 찾아 재시도하고 캐시까지 갱신한다(#5586).

```swift
if self.axUiElement!.raiseWindow() == .invalidUIElement, let fresh = self.refreshedAxElement() {
    fresh.raiseWindow()
    ...  // 캐시 교체
}
```

우리 `AX.perform`은 `Bool`을 돌려주지만 `WindowActivator.raiseTargetWindowOnly`와 `raiseWithAccessibility`가 **둘 다 무시한다.** 그래서 핸들이 죽으면 0단도 1단도 같은 죽은 핸들로 실패하고 **2단 `reopen`까지 내려간다** — 앱 전체가 활성화되어 다른 창까지 딸려 올라온다. 창 하나만 세우려던 것이 무너진다.

**규칙 1번과 충돌하지 않는다.** `.invalidUIElement`는 "됐는가"가 아니라 **"이 핸들이 죽었는가"**다. 판정은 여전히 `hasArrived`가 하고, 재획득은 그 전에 손에 든 것을 고치는 일이다.

**우리에게는 이 수정이 다른 증상을 고쳤다.** alt-tab에서는 "raise가 안 되는 것"이지만, 우리는 사다리가 있어 0단·1단이 **같은 손잡이로 함께 실패**하면 2단 `reopen`까지 내려가고 **그 앱의 다른 창이 전부 딸려 올라온다.** 같은 코드가 양쪽에서 서로 다른 증상을 막는다.

**캐시 갱신도 따랐다 — 다만 구조를 먼저 고쳐야 했다.**

처음에는 재획득만 하고 그 자리에서 버렸다. 재서 보니 죽은 손잡이는 드물고(스냅샷 0/8, 활성화 15회 중 0회) 재획득은 0.912ms로 값싸서, 되묶을 값어치가 없어 보였다. **그 판단이 틀렸다** — 활성화 경로만 봤기 때문이다.

죽은 손잡이는 활성화만 망가뜨리지 않는다. **그 손잡이에 건 알림도 죽은 element에 걸린 채 남아**(`AXNotificationBridge.observeWindow`) 제목 변경·최소화·파괴를 놓친다. 재획득만으로는 안 고쳐지고, 눈에 잘 띄지도 않는다.

되묶으려면 **신원이 손잡이와 분리돼 있어야 한다.** 우리 `WindowInfo.Identity`는 `case window(WindowHandle)`이라 손잡이가 곧 신원이었고, 갈아 끼우면 그 창이 새 창이 되어 최근 사용순·발견 순번·셀 매핑이 모두 끊겼다. 그래서 신원을 **창 번호 기반**으로 옮겼다.

```swift
case window(CGWindowID)      // 손접근성이든 WindowServer든 같은 창이면 같은 항목
case handle(WindowHandle)    // 창 번호를 못 얻은 경우만
case application(pid_t)
```

**부수 이득** — 전에는 같은 창이라도 AX로 찾으면 `.window`, WS로 찾으면 `.windowServer`라 다른 항목이었다. 카카오톡처럼 `AX 0 → 1 → 2`로 오가는 앱은 그때마다 새 창으로 취급돼 최근 사용순이 튀었는데, 그것도 함께 고쳐졌다.

**도입하면** — 창 번호로 `AXUIElement`를 다시 찾는 코드는 이미 있다. `WindowActivator.dismissPreparedWindow`가 앱의 `kAXWindows`를 열거해 `WindowIdentity.windowID`로 맞춰 보는 바로 그 패턴이다. 그것을 뽑아 두 곳에서 부르면 된다.

---

## 2. 창 목록을 회차마다 수십 번 다시 훑는다

`WindowActivator.hasArrived` 한 번이 `CGWindowListCopyWindowInfo`를 최대 3회 부른다.

```
도착했음                 1회
창이 있는데 앞이 아님      2회
창이 사라짐               3회
```

`settles`가 이걸 40ms 간격으로 5번 하고, 사다리가 3단이므로 **한 번 전환에 최대 45회**다. `WindowPreview`도 50ms마다 `frame(of:)`으로 따로 훑는다.

alt-tab은 `SLSWindowQueryWindows`로 **IPC 한 번에** wid·pid·attributes·level·spaceTypeMask·title·bounds를 다 읽는다. 잰 값이 주석에 있다.

```
유휴 시 화면 전체:  ~84µs
Space 전환 중:      ~27ms
```

**재 봤다.** 우리 쪽 `optionAll` 조회는 창 303개 기준 **중앙값 3.140ms**로 alt-tab의 37배다.

```
25ms 주기 루프 하나 = 초당 149ms  (메인 스레드의 15%)
다섯 앱이 동시에 준비 중  = 초당 746ms  (75%)
```

**그래서 이 항목은 성능 개선이 아니라 정확성 문제다.** 메인 스레드가 포화되면 25ms 주기가 밀리고 닫힘 확인이 어긋나, 빠르게 전환할 때 미리 연 창이 미아가 된다.

`WindowServerSnapshot`은 이미 인스턴스에 결과를 담아 나눠 쓰는 설계인데(초기화 주석에 그 이유가 적혀 있다), `exists`·`frame`·`isShowing`·`isFrontmost`·`hasPresentableWindow`가 전부 `static`이라 그 캐시를 우회한다. **구조를 바꾸지 않고 원래 설계로 되돌리는 것만으로** 줄어든다.

**도입하면** — 비공개 API 없이 된다. 한 회차 안에서 스냅샷 수명을 어디까지 볼지만 정하면 된다(활성화 한 단마다? 확인 한 번마다?). 너무 길게 잡으면 낡은 상태로 판정하게 되므로 그게 유일한 판단 지점이다.

---

## 3. 손접근성 호출이 메인 스레드를 막는다

AX와 CGS 호출은 **상대 앱이 바쁘면 블록되는 Mach IPC다.** 응답 없는 앱 하나가 스위처 전체를 멈출 수 있다.

alt-tab은 스케줄러를 셋 두고 전부 메인 밖에서 돌린다.

| 스케줄러 | 하는 일 |
|---|---|
| `AXCallScheduler` | pid별 직렬화 — 같은 앱에 동시 요청을 쌓지 않는다 |
| `CGSCallScheduler` | WindowServer 쿼리 |
| `ProcessCallScheduler` | 프로세스 조회 |

`WindowServerQuery`에는 이렇게 못 박혀 있다.

> MUST run off the main thread: the query blocks while the WindowServer is busy

자기 프로세스의 AX만 예외로 메인에 남긴다 — 그건 IPC가 아니라 AppKit 인-프로세스 호출이라 메인 밖에서 부르면 AppKit 해체와 경합한다.

우리는 `AccessibilitySource`·`WindowRegistry`·`WindowActivator` 전부 `@MainActor`에서 AX를 직접 부른다.

**재 봤다.** 앱마다 창 목록을 물어보는 데 6~136ms가 들고, 앱 11개 **전체 스캔이 255ms**다. 그동안 메인 스레드가 막힌다.

```
Code 6.0 · Slack 7.2 · Chrome 10.3 · Claude 21.6 · 메모 26.4 · DBeaver 136.0 (ms)
```

DBeaver 하나가 136ms다. 상한이 1초이므로 **응답 없는 앱 하나가 스위처를 1초 세울 수 있다.**

**도입하면** — Swift 6 동시성 모델에서 `AXUIElement`를 액터 경계 밖으로 넘기는 일이라 간단하지 않다. `WindowHandle`이 `Sendable`인지부터 봐야 한다.

---

## 4. 썸네일을 한 장씩 순서대로 찍는다

`ThumbnailStore.load`는 창 하나를 찍고 돌아와 반영한 뒤 다음 창으로 간다. 한 장에 10~30ms이므로 창이 10개면 100~300ms가 순차로 쌓인다.

alt-tab은 `screenshotsQueue`를 **8-way 동시**로 돌리고, wid별 스로틀을 걸고, **선택된 창을 먼저 큐에 넣는다**(`prioritizedIds`).

우리도 호출부가 순서를 정해 넘기는 것까지는 같지만(주석에 그 의도가 적혀 있다), 동시 실행이 없어 뒤쪽 창은 그만큼 늦는다.

**재 봤다.** `CGSHWCaptureWindowList`는 동시 호출에 안전하다. 창 8개 기준:

```
순차  8/8 성공, 내용 있음 8개, 188ms
동시  8/8 성공, 내용 있음 8개,  74ms   ← 2.5배
```

크기와 내용 유무가 모두 일치했다. 자가 진단이 매번 이 대조를 다시 하므로 시스템이 바뀌면 드러난다.

**도입하면** — 전제가 확인됐으니 `ThumbnailStore.load`의 순차 루프를 동시 실행으로 바꾸는 일만 남는다. 선택 항목을 먼저 넣는 순서는 이미 호출부가 정해 넘기고 있다.

---

## 5. 창 상태 변화를 앱이 알려줄 때만 안다

우리 창 목록은 손접근성 알림(`AXNotificationBridge`)으로 갱신된다. **앱이 알려주지 않으면 모른다.**

alt-tab은 `SLSRegisterConnectionNotifyProc`으로 WindowServer 알림을 직접 구독한다. 창 생성·파괴·포커스·이동·크기 변경·Space 편입/이탈이 전부 온다. 이유가 소스에 적혀 있다.

> immune to a busy or AX-lying app (e.g. Electron throwing away its AX tree)

우리가 이미 겪은 것과 같은 문제다 — 손접근성에 창을 전혀 내주지 않는 앱이 있어(`WindowServerSource` 주석의 Claude·카카오톡·GitHub Desktop) 폴백을 뒀다. alt-tab은 그 폴백을 **주 경로로 삼았다.**

우리의 보완책은 재스캔이다. 시작 2초 뒤 한 번(`WindowRegistry.followUpScanDelay`), 앱이 활성화될 때마다 한 번. 그 사이의 변화는 스위처를 열 때까지 모른다.

**화면 구성 변경도 구독하지 않는다**(2026-09-11 탐색 테스트 2차, 코드로 확인). `Sources` 전체에
`displayReconfiguration` · `didChangeScreenParametersNotification` ·
`CGDisplayRegisterReconfigurationCallback`이 **한 건도 없다.** 배치가 바뀌면 `ThumbnailStore`가
캡처할 때마다 읽는 `NSScreen.screens`와 다음 회차의 패널 배치 계산이 알아서 새 값을 쓰는 데
의존한다. **잘못된 배치를 실제로 관측하지는 못했으므로 결함으로 올리지 않는다** — 모니터를
원격으로 뺄 수 없고, 배치·배율을 바꾸면 OS가 사용자 창을 재배치해 "사용자 창을 건드리지 않는다"는
제약과 부딪혔다. 사람이 직접 재는 절차는 `specs/tests/탐색-테스트-2차-2026-09-11.md` §4-H'에 있다.

**도입하면** — 진실의 원천을 바꾸는 일이라 창 목록 전체가 영향받는다. 그리고 `SLSRegisterConnectionNotifyProc`은 `@_silgen_name`이든 dlsym이든 **비공개 심볼 하나에 창 목록 전체를 매다는 것**이라 규칙 4번의 "물러날 길"을 어떻게 둘지가 먼저다. 지금 구조를 유지한 채 얻을 수 있는 것은 아니다.

---

## 6. Space 개념이 없다

alt-tab에는 Space가 전면적으로 있다.

| | 하는 일 |
|---|---|
| `Spaces.swift` | Space 목록·현재 Space·화면별 Space 지도 |
| 원 Space 복원 | `_SLPS`가 오염시킨 front process를 `SLSSpaceSetFrontPSN`으로 되돌림 (#4507) |
| 전환 노이즈 억제 | Space 전환 전후 0.5초 동안 창 생성/파괴 무시 |
| 다른 Space 창 획득 | `_AXUIElementCreateWithRemoteToken` 브루트포스 |
| `spacesToShow` | Space별 목록 필터 |

우리에게 **당장 문제가 되는 것은 원 Space 복원 하나다.** `FrontWindow.raise`는 전역 front를 바꾸므로, 다른 Space에 그 앱의 창이 있으면 그 Space의 front까지 우리 앱으로 바뀐다. 나중에 그 Space로 돌아가면 엉뚱한 창이 떠 있다. 다중 Space를 쓰지 않으면 드러나지 않는다.

**처음 쟀다 — 목록에서 창이 빠진다**(2026-09-11 탐색 테스트 2차). 창 둘을 가진 자체 시험 앱에서
한쪽을 네이티브 전체 화면으로 다른 Space에 두자, `kAXWindowsAttribute`가 **성공 응답으로 한 개만**
답했다. AltTeb은 `AX 1 → 대상 1`로 기록해 전체 화면 창을 목록에 넣지 못했다. 원문은
`docs/verified-system-behaviors.md`의 "AX는 앱의 창을 일부만 답할 수 있다"에 있다.

이것이 이 격차의 **가장 값싼 증상**이다. Space를 도입하지 않고도 줄일 수 있는 여지가 있다 —
지금 `AccessibilitySource`는 AX가 **하나라도** 답하면 WindowServer를 보지 않는데, 그 조건이
"AX가 0개"만 폴백으로 다루기 때문이다. 다만 두 소스를 합치면 **같은 창이 둘로 보이는 문제**가
따라오므로 `WindowInfo.Identity`와 함께 설계해야 한다. 한 표본이고 실제 앱 빈도는 미측정이다.

**도입하면** — 새 축이다. 최소한으로 하려면 원 Space 복원만 떼어 올 수 있는데, 그것도 `CGSManagedDisplayGetCurrentSpace`·`SLSSpaceSetFrontPSN` 두 심볼이 더 필요하다. 먼저 잴 것: 다중 Space에서 실제로 오염이 나는지. 그리고 AX 부분 응답이 전체 화면 말고도 일어나는지.

---

## 7. 탭을 창으로 보지 않는다

Safari·터미널·Finder의 **탭은 창처럼 다뤄져야 할 때가 있다.** alt-tab은 `AXTabGroup`을 읽어 탭 그룹을 인식하고, "탭마다 별도 창으로" / "그룹으로 묶어서"를 사용자가 고르게 한다.

비활성 탭은 다루기 까다롭다는 것도 소스에 남아 있다 — 화면에 없고, CGS는 어느 Space에도 올려두지 않으며, 탭을 바꿔도 **포커스 이벤트가 아예 오지 않는다**(Space 편입/이탈 이벤트로만 알 수 있다).

우리는 탭 개념이 없다. 비활성 탭이 우리 목록에 **어떻게 잡히는지 재 본 적이 없다.** `WindowSelection.preferred`가 제목·화면 여부·크기로 거르므로 아마 활성 탭 하나만 남을 텐데, 그게 의도한 것인지 우연인지 모른다.

**도입하면** — 먼저 잴 것. Safari에 탭 3개를 띄우고 우리 목록에 몇 개가 잡히는지. 결과에 따라 할 일이 달라진다.

---

## 8. 활성화 직후의 MRU가 어긋날 수 있다

앱이 활성화될 때 macOS는 **그 앱의 창 여러 개에 대해 포커스 이벤트를 연달아 쏜다.** 첫 번째가 진짜 포커스이고 나머지는 단순히 위로 올라온 창들이다.

alt-tab은 이걸 회귀 두 번을 겪고 `ActivationFocusResolver`라는 순수 판정으로 뽑았다(#5596).

- 활성화의 **첫 이벤트만** 최근 사용순을 올린다
- 나머지는 삼킨다 — 안 그러면 그 앱의 창 순서가 뒤집힌다
- 손접근성으로 읽는 보조 경로는 **진짜 이벤트가 왔으면 양보한다** (읽기가 앱 내부 갱신과 경합해 이전 창을 돌려주기도 한다)
- 우리가 방금 활성화한 창은 **미리 기록해 둔다**(`noteAltTabInitiatedFocus`) — 알아낼 필요 없이 이미 알고 있으므로

우리 `WindowRegistry.promoteFocusedWindow`는 앱이 활성화되면 `kAXFocusedWindow`를 읽어 그 창을 올린다. 위의 세 번째 항목, **읽기가 이전 창을 돌려주는 경합**에 그대로 노출된다.

**도입하면** — 그 경합이 우리에게도 나는지 먼저 재야 한다. 창 여러 개인 앱(Chrome·VSCode)에서 창을 바꿔 가며 전환하고 목록 순서가 맞는지 보면 된다. 나면 `MRUMerge` 옆에 순수 판정을 하나 더 두는 모양이 된다.

---

## 9. 잰 것을 테스트로 굳히지 않는다

우리는 규칙 7번대로 **재고 나서 고친다.** 그런데 잰 값은 문서에만 남고, 다음에 그 자리를 고칠 때 다시 재야 한다.

alt-tab은 한 단계 더 간다. `RealWorldScenariosSpecs.md`에 그 방법이 적혀 있다.

> 실제 기계에서 기록한 **원시 API 출력**(AXTitle · AXSubrole · AXTabGroup 제목 · WindowServer bounds · `CGSCopySpacesForWindows` · minimized · fullscreen)을 고정 코퍼스로 두고, 순수 커널에 먹인다. **파생된 값(`isTabbed`, 그룹핑)은 저장하지 않는다** — 각 테스트가 캡처를 자기 커널이 필요로 하는 레코드로 투영한다. 그래서 커널을 리팩터링해도 **기록이 아니라 투영만** 바뀐다.

그리고 규율이 하나 붙어 있다.

> **숫자를 손으로 조정해 테스트를 통과시키지 마라.** 동작이 바뀌었으면 기대값을 바꿔라.

실제로 그 코퍼스가 버그를 잡았다 — 터미널 4탭 병합 기록의 창 위치를 모두 같은 좌표로 적어 두었더니 모든 커널 테스트가 통과했는데 **실제로는 그룹이 만들어지지 않았다.** OS는 병합 시 탭 위치를 수렴시키지 않고 29px씩 계단으로 남긴다는 것을 다시 재서 기록을 고쳤다.

**따랐다.** `Tests/AltTebCoreTests/RealWorld/`에 같은 모양으로 두었다.

- `RecordedWindows.swift` — 자가 진단과 로그에서 그대로 옮긴 원시 값. **파생된 것은 담지 않는다.**
- `RealWorldWindowsTests.swift` — 그 값을 목록 판정에 먹이는 테스트 10건

굳힌 것은 우리가 이미 데인 자리들이다.

| 기록 | 무엇을 막나 |
|---|---|
| 카카오톡·Finder가 닫은 뒤 남긴 30~33px 조각 25개 | 조각을 창으로 세면 앱 항목이 안 나온다 |
| 화면 폭만 한 3008×30 조각 | **한 변만 보면 통과한다** — 양변을 보는 이유 |
| 닫은 직후의 926×442 유령 창 | **크기로는 못 거른다** — 문턱을 올려 고치려는 시도를 반증한다 |
| Chrome 정상 창 3개 | 걸러내기가 과해지지 않았는지 |

세 번째가 특히 값어치가 있다. 정상 창(1470×922)과 유령 창(926×442)이 **같은 크기 범위**라 문턱으로는 가를 수 없다는 것을 테스트가 못 박는다.

받쳐 주려고 `RawWindow` 값 타입을 도입했다. 시스템 딕셔너리는 거기서 끝나고 판정은 순수 함수가 되어, **테스트가 시스템 없이 같은 판정을 부를 수 있다**(alt-tab의 `WsRawWindow` + `WsWindowState`와 같은 갈래).

---

---

## 11. 유령 창을 목록에서 걸러내지 않는다

**유령 창** — API는 창이라고 답하는데 사용자에게 보여줄 것이 없는 창이다. alt-tab이 `PhantomWindowDetection.swift`에 조사 기록을 남겨 두었다. Outlook 알림(alpha=0으로 살려 둠), Electron `BrowserWindow({show: false})`·`hide()`(`orderOut:`을 부르지만 NSWindow는 보존), WeChat·Teams·DingTalk(alpha=0 + 크기 조작). 이슈 #5170 #5448 #5495 #5496 #5508 #5530.

우리 카카오톡·Finder도 같은 부류다 — 창을 닫은 직후 정상 크기의 창을 화면 밖에 남긴다.

alt-tab의 판정(`PhantomWindowDetector.cgsVerdict`)은 CGS 두 목록을 비교한다.

```
visible = CGSCopyWindowsWithOptionsAndTags(모든 Space, invisible 태그 제외)
all     = CGSCopyWindowsWithOptionsAndTags(모든 Space, 태그 포함)

탭·최소화·숨긴 앱이면      → 유령 아님 (정당한 이유로 목록에 없다)
all에도 없으면             → 유령 (강한 신호)
visible에 있으면           → 유령 아님
알려진 Space가 다 안 보이면 → 유령 아님 (다른 Space 창)
그 외                      → 유령 (약한 신호: alpha=0 / orderOut)
```

**미리보기 쪽은 alt-tab과 같은 규칙으로 맞췄다** — `previewSelectedIfNeeded`가 `thumbnail`이 없으면 `orderOut(nil)`으로 접듯, 우리 `WindowPreview.draw`도 **보여줄 그림이 있어야만** 띄운다. 전에는 자리를 알면 테두리부터 두르고 그림을 기다렸는데, 그림이 영영 오지 않는 창에서는 **닫히기 전 자리를 가리켰다가 사라지는** 결과가 됐다.

우리 신호는 **캡처 실패**다(`docs/verified-system-behaviors.md`의 "닫은 직후에는…"). CGS 태그와 근거가 다르지만 결론이 같고, 비공개 심볼을 늘리지 않는다.

**남은 격차** — 목록에는 그 항목이 여전히 "창 있는 앱"으로 실린다. 그래서 셀에 "열린 창 없음" 점선이 뜨지 않아 사용자에게는 **캡처를 기다리는 칸**처럼 보인다. 확정하면 정상적으로 열리므로 동작은 맞다.

**도입하면** — 캡처 실패를 목록 단계로 끌어올리려면 순서가 뒤집힌다(목록을 만들 때는 아직 안 찍었다). alt-tab처럼 CGS 태그를 쓰면 찍기 전에 알 수 있으나 `CGSCopyWindowsWithOptionsAndTags`가 필요하다. **먼저 잴 것** — 셀 표시만 고쳐도 충분한지, 아니면 목록에서 빼야 하는지.

---

## 12~16. 설정창

alt-tab의 설정은 사이드바 4구역(Appearance · Controls · General · Exceptions)이고 우리는 탭 4개(외형 · 창 목록 · 조작 · 일반)다. **모양의 격차는 없다** — 항목 수가 비슷해 사이드바로 바꿀 값이 없고, 저쪽의 설정 검색(`SettingsSearch` 300줄)도 우리 항목 12개에는 과하다. 갈린 곳은 아래 다섯이다.

### 12. 설정이 저장되지 않아도 알아채지 못한다 — 가장 값어치 있다

`~/Library/Preferences/com.local.altteb.plist`가 **symlink이거나 쓰기 불가면 설정이 매번 초기화된다.** Mackup 같은 dotfile 매니저가 홈 설정을 심볼릭 링크로 바꿔 두면 그렇게 되는데, macOS는 symlink 환경설정을 지원하지 않는다. 사용자 눈에는 앱이 설정을 못 지키는 것으로 보인다(alt-tab issue #5790).

alt-tab의 `PreferencesPersistenceCheck`는 실행할 때마다 검사해 알린다. **"다시 보지 않기"가 없다** — 그 플래그도 저장이 안 되기 때문이다. 구조가 우리 규칙 5번 그대로다.

| | 하는 일 |
|---|---|
| `PreferencesPersistenceCheck` | 파일 상태 수집(백그라운드) · 다이얼로그 표시 |
| `PreferencesPersistenceProbe` | **순수 판정** — `SuiteFacts` → `.broken(symlinked:unwritable:)` |
| `…ProbeTests.swift` + `Specs.md` | 판정 테스트 |

`attributesOfItem(atPath:)`가 `lstat` 의미라 링크가 끊겨 있어도 잡힌다는 점이 핵심이다.

### 13. 설정을 초기화할 길이 없다

alt-tab: 내보내기 · 가져오기 · **초기화 후 재시작**(파괴적 버튼 표시). 우리는 키가 12개뿐이라 내보내기·가져오기는 과하지만, 초기화는 지금 `defaults delete com.local.altteb` 말고는 길이 없다.

### 14. 설정 마이그레이션이 없다

우리 `UserDefaults.enumValue`는 저장된 rawValue가 지금 enum과 맞지 않으면 **말없이 기본값으로 떨어진다.** `WindowOrder.recentlyFocused` 같은 케이스 이름을 바꾸는 순간 사용자 설정이 조용히 초기화된다는 뜻이다.

alt-tab은 428줄짜리 `PreferencesMigrations` + Specs + 테스트를 들고 있다. 우리는 아직 이름을 바꾼 적이 없어 급하지 않다. **키나 케이스 이름을 바꾸기로 할 때 이 항목을 먼저 본다.**

### 15. 백그라운드 캡처를 끌 수 없다

alt-tab의 `captureWindowsInBackground` 토글은 끄면 **macOS 화면 기록 표시등(보라색)이 뜨지 않고 DRM 영상 재생 시 깜빡임이 없다.** 대신 썸네일이 덜 최신이 된다.

우리는 썸네일 모드에서 늘 캡처하므로 표시등이 계속 붙는다. 다만 우리는 **그림이 없으면 미리보기를 아예 띄우지 않으므로**(규칙 6번), 이 토글을 그대로 옮기면 미리보기가 통째로 사라진다. 넣으려면 "캡처를 언제 하는가"와 "미리보기를 띄우는 조건"의 관계부터 정해야 한다.

### 16. 트리거 키가 Tab 고정이다

alt-tab은 임의 조합을 녹음하는 `CustomRecorderControl`과 단축키 세트 여러 벌을 준다. 우리는 유지 키 3종(⌥/⌘/⌃) 중 고르고 트리거는 Tab 고정이라 `⌥+\`` 같은 것을 쓸 수 없다.

`KeyCode.graveAccent`가 쓰이지 않은 채 남아 있는 것이 이 격차 때문이다 — 미사용으로 보고 지우지 않는다. 손댈 곳은 `Preferences.shortcut`(지금은 `KeyCode.tab`을 고정으로 넣는다)과 설정 UI다.

---

## 따르기로 한 판단 (되돌리지 않기 위해)

alt-tab과 우리가 갈린 자리 중, **판단을 내리고 끝낸 것**을 적는다. 다시 꺼내려면 여기 적힌 근거부터 반박해야 한다.

### 창 없는 앱에 창을 미리 열지 않는다 — alt-tab을 따랐다

한때 우리만 `PreparedWindows`로 카카오톡·Finder의 창을 미리 열어 미리보기를 만들었다. **걷어냈다.**

`openApplication`은 보내고 나면 무를 수 없어 마우스로 훑는 길에 스친 앱마다 창이 떴고, 되돌리기가 계속 어긋나 화면에 남았다. 머무름 지연(250ms)으로 요청을 줄여도 마찬가지였다. 그리고 **조사한 다섯 구현이 모두 같은 자리에 있었다** — alt-tab · yabai · AeroSpace · Amethyst · Hammerspoon 중 창 없는 앱의 미리보기를 만드는 곳은 하나도 없다. Hammerspoon은 Finder 전용 분기를 넣었다가 주석 처리하고 되돌린 흔적까지 남아 있다.

다섯이 독립적으로 같은 결론에 도달했다는 것은, 이것이 **아직 못 푼 문제가 아니라 값어치보다 비용이 큰 문제**라는 뜻이다.

### 정렬에 버킷을 두지 않는다 — 이미 내린 판단이었다

alt-tab은 정렬 **전에** 뒤로 밀 무리를 가른다(`WindowOrderResolver`) — 창 없는 앱 · 숨긴 앱 · 최소화 창을 맨 뒤로 보내고 그 안에서 정렬한다.

우리는 하지 않는다. `WindowOrdering`의 주석이 그 이유다.

> 선택한 기준 **하나만** 적용한다. 최소화된 창이나 창을 못 읽은 앱을 따로 뒤로 미는 식으로 손대면, 이름순을 골라도 같은 앱이 목록 여기저기에 흩어져 정렬이 깨진 것처럼 보인다. **최소화된 창을 목록에서 빼고 싶으면 정렬이 아니라 필터로 거른다.**

그 필터가 이미 있다 — `Preferences.showMinimizedWindows`. 방해가 되면 **뒤로 미는 게 아니라 안 보이게** 한다.

한때 이 항목이 "격차"로 적혀 있었다. 코드에는 판단이 내려져 있는데 문서만 따라오지 못한 것이라 여기로 옮겼다(규칙 9번).

### 업데이트는 확인만 하고 설치하지 않는다 — Sparkle을 따르지 않았다

alt-tab은 Sparkle을 `vendor/`에 통째로 넣고 3단 정책(확인 안 함 / 주기 확인 / **자동 설치**)을 준다. 우리는 **확인하고 릴리스 페이지를 열어 주는 데서 멈춘다.**

**Gatekeeper 때문이다.** 내려받은 파일에는 macOS가 `com.apple.quarantine`을 붙이고, 공증되지 않은 앱은 실행을 거부한다. 우리 번들은 `AltTeb Dev` — `bundle.sh`가 만드는 **이 기계 전용 자체 서명**이다. 지금 실행되는 것은 이 기계에서 만들어 이 기계에서 열기 때문이지, 내려받으면 통과하지 못한다. 그러니 자동 설치를 붙이면 이렇게 된다.

```
새 버전 감지 → 내려받기 → 앱 교체 → 재실행 → "손상되었기 때문에 열 수 없습니다"
```

업데이트가 아니라 **앱을 죽이는 기능**이다. 게다가 배포처가 없으면 테스트조차 못 하므로 규칙 7번에도 걸린다.

넘어가려면 Developer ID Application 인증서(Apple Developer Program 연 $99)와 `notarytool` 공증이 함께 와야 하고, Sparkle까지 가면 appcast 호스팅 · EdDSA 서명 키 · `bundle.sh`에 XPC 헬퍼 복사와 안쪽부터의 서명이 더 붙는다. **돈과 계정이 걸린 문제라 코드로 넘을 수 없다.**

확인만 하는 쪽은 **의존성이 0이고** 판정을 순수 함수로 뽑을 수 있다(`SemanticVersion` · `UpdateAvailability`). 서명·공증이 갖춰지면 지금 코드가 그대로 앞단이 되고 뒤에 설치기만 붙으므로 버리는 것이 없다.

**릴리스가 없으면 태그를 본다.** 릴리스를 만들지 않고 태그만 미는 저장소가 흔한데, `/releases/latest`가 404를 돌려주는 것을 실패로 보고하면 사용자에게는 "저장소를 못 찾았다"로 읽힌다. `/tags`는 버전순으로 오지 않으므로(`git/git`은 `v2.55.0` 다음에 `v2.55.0-rc2`가 온다) 우리가 정렬한다 — 문자열로 정렬하면 `v0.9.0`이 `v0.10.0`보다 뒤로 간다.

**확인은 1시간마다**다(실행 30초 뒤 시작). 메뉴바 앱은 며칠씩 떠 있어 실행할 때 한 번만 확인하면 사실상 확인이 되지 않는다. 창 목록 폴링과 달리 시간당 HTTP 요청 하나라 부하로 셀 것이 없다(GitHub 비인증 한도는 IP당 시간 60회).

주기 루프는 `isDue`를 보지 않는다 — 간격이 같아 재는 시점이 조금만 어긋나도 한 주기를 통째로 건너뛴다. `isDue`는 예고 없이 불리는 자리(설정 창 열기)에서 요청이 겹치지 않게 막는 용도다.

**알림은 메뉴바에만 남긴다.** 새 버전이 있으면 우클릭 메뉴 맨 위에 항목이 생기고, 없으면 흔적이 없다. macOS 알림 배너는 쓰지 않았다 — 이미 손쉬운 사용·화면 기록 두 권한을 요구하는 앱이라 세 번째 권한을 더할 값이 없고, 거절당하면 조용히 안 뜨는 길로 떨어진다.

### 우리가 계속 다르게 하는 것

| 우리 | alt-tab | 왜 |
|---|---|---|
| 비공개 심볼을 **dlsym**으로만 (5개) | `@_silgen_name` 30개 이상 | 심볼이 사라져도 앱이 실행된다. 저쪽은 실행조차 못 한다 |
| **앱 이름으로 분기하지 않는다** | 하드코딩 규칙 20여 개 | 표본이 작아 롱테일을 떠안을 이유가 없다. 대신 창 상태로만 가른다 |
| 활성화를 **결과로 판정**(`hasArrived`) | 시퀀스를 한 번에, 확인 없음 | 우리는 창 상태를 정확히 모르므로 해 보고 결과를 봐야 한다 |
| 캡처 **내용 검사**(`CaptureQuality`) | 없음 (CGS 태그로 걸러냄) | 우리는 픽셀만 볼 수 있다 |
| 앱 안 **자가 진단**(`--selftest`) | QA 메뉴·디버그 창 | 권한이 서명에 묶여 있어 앱 자신이 재야 한다 |

---

## 재는 방법

여기 있는 것 중 "먼저 잴 것"이 붙은 항목은 손대기 전에 재야 한다. 규칙 7번 그대로다.

```bash
./Scripts/bundle.sh
open -n /Applications/AltTeb.app --args --selftest /tmp/r.txt
/usr/bin/log stream --predicate 'subsystem == "com.local.altteb"' --level debug
```

alt-tab 소스를 다시 받아 볼 때는 파일 트리부터 뜬다.

```bash
curl -sL 'https://api.github.com/repos/lwouis/alt-tab-macos/git/trees/master?recursive=1' \
  | python3 -c "import json,sys; [print(t['path']) for t in json.load(sys.stdin)['tree'] if t['path'].endswith('.swift')]"
curl -sL https://raw.githubusercontent.com/lwouis/alt-tab-macos/master/<경로>
```

**`*Specs.md`를 먼저 본다.** 26개 순수 커널마다 명세·테스트·구현이 3종 세트로 묶여 있고, 그 자리에서 무엇에 데었는지가 이슈 번호와 함께 적혀 있다.

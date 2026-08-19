# 확인된 시스템 동작

이 앱의 판정은 대부분 macOS API가 무엇을 돌려주느냐에 기대고 있다. 그 API들은 **이름에서 짐작한 것과 다르게 동작하는 경우가 잦고, 실패를 조용히 숨긴다.** 아래는 짐작이 아니라 이 기계에서 실제로 재 본 결과다.

새 API에 기대기 전에 여기 있는지 먼저 보고, 없으면 재 보고 나서 쓴다. 재는 방법은 맨 아래에 있다.

---

## 창 조회

### `CGWindowListCopyWindowInfo([.optionIncludingWindow], id)` — 화면에 있는 창만 걸린다

창 하나만 물어보는 값싼 조회로 보이지만 **화면 필터가 숨어 있다.**

```
화면에 있는 창:  optionIncludingWindow: true   optionAll: true
화면 밖 창:      optionIncludingWindow: false  optionAll: true
```

최소화·숨김 창을 "사라졌다"고 판정하게 되어, 그 앱의 다른 창이 이미 앞에 있으면 전환이 통째로 건너뛰어졌다. `WindowServerSnapshot.exists`는 전체 목록을 훑는 쪽을 쓴다.

### `kCGWindowIsOnscreen`은 "보이는가"가 아니라 "화면에 올라와 있는가"

다른 창에 완전히 가려져 있어도 참이다. 최소화·숨김·다른 Space일 때 거짓이 된다.

### 조회 한 번이 3ms다 — 값싼 호출이 아니다

20회씩 재어 중앙값 / 최소 / 최대 (ms).

```
optionAll           3.140 / 2.630 / 4.275   창 303개
optionOnScreenOnly  0.592 / 0.553 / 2.166   창 54개
스냅샷 하나(둘 합)   3.732
```

alt-tab-macos가 `SLSWindowQueryWindows` 배치 쿼리로 재 둔 값은 **0.084ms**다. 우리 쪽이 37배 비싸다.

**이 숫자가 판정 구조를 좌우한다.** `hasArrived` 한 번이 최대 3회를 부르고, 미리보기는 50ms마다 자리를 다시 묻는다.

```
25ms 주기 루프 하나 = 초당 149ms  (메인 스레드의 15%)
다섯 앱이 동시에 준비 중  = 초당 746ms  (75%)
```

여기에 미리보기 자리 맞추기(50ms마다)와 활성화 확인까지 겹치면 메인 스레드가 포화된다. 그러면 25ms 주기가 밀리고 닫힘 확인이 어긋난다 — **빠르게 전환할 때 나는 경합 버그의 증폭기다.**

### 전체 목록에는 닫힌 창의 껍데기가 남는다

창을 모두 닫아 둔 상태에서 `[.optionAll]`로 조회한 결과다.

```
카카오톡  1920x30 · 3008x30 · 1470x33 짜리 조각 11개
Finder   1920x30 · 3008x30 · 1470x33 짜리 조각 13개
```

크기를 보지 않으면 이것들이 "창이 존재한다"로 읽힌다. 그 탓에 **이미 닫힌 창에 500ms 동안 닫기 버튼을 계속 눌렀고**, 전환이 끝났는데도 끝나지 않은 것으로 판정했다. `WindowServerSnapshot.exists`는 `WindowSelection.isPresentable`(양변 120pt 이상)을 함께 본다.

### 한 비트로는 최소화·숨김·다른 Space·닫힘이 구분되지 않는다

alt-tab-macos도 같은 결론에 이르렀다 — `src/windowserver/WsWindowStateSpecs.md`:

> the WS ordered-out bit conflates minimize with app-hide / other-Space / closing

그래서 **"닫혔는가"는 시스템에 물을 수 없는 질문이다.** 물을 수 있는 것은 "화면에 올라와 있는가"뿐이고(`WindowServerSnapshot`이 화면 목록으로 답한다), 최소화 여부는 손접근성의 `kAXMinimized`로 따로 읽어야 한다.

단, **AX 핸들이 있는 창이라면 물을 수 있다** — `kAXRole` 읽기가 `.invalidUIElement`를 돌려주면 그 창은 닫힌 것이다(아래 "손접근성에 창을 내주는 앱" 참고).

---

## 활성화

### `NSRunningApplication.activate()` — 창이 없는 앱을 되살리지 못한다

```
카카오톡:        activate만으로 창 복귀 → 아니오
GitHub Desktop: activate만으로 창 복귀 → 아니오
Finder:         activate만으로 창 복귀 → 아니오
```

또한 **호출한 앱이 비활성이면 성공을 반환하고도 무시된다.** 스위처는 포커스를 뺏지 않는 패널이라 늘 비활성이므로 이 경로는 믿을 수 없다. `NSWorkspace.openApplication`(reopen)만이 창을 되살린다.

### `NSWorkspace.openApplication(activates: false)` — 앱이 스스로 앞으로 나올 수 있다

```
카카오톡: 창 생성 → 예 | 맨 앞 앱 Chrome → 카카오톡   ← 활성화하지 말라고 해도 나옴
Finder:  창 생성 → 예 | 맨 앞 앱 그대로              ← 조용히 열림
```

요청부터 창이 실제로 뜨기까지 걸린 시간이다.

```
카카오톡  65 · 70 · 106 · 129 · 147ms  (5회)
Finder                          233ms
```

**이 시간은 비어 있지 않다.** 그 사이에 선택이 지나가면 창은 뜨는데 닫을 사람이 없다. 미리보기를 위해 창을 열었다가 되돌리는 기능을 걷어낸 이유 중 하나이며, 되살리려는 사람은 이 값부터 본다(`docs/alt-tab-macos-gaps.md`).

지금 이 경로(`activates: false`)를 쓰는 곳은 없다. 창을 여는 것은 확정했을 때 `activates: true`로만 한다(`WindowActivator.reopen`).

### `_SLPSSetFrontProcessWithOptions` (SkyLight) — 성공을 반환하고도 아무 일이 없다

`setFront=0`(성공)을 돌려주면서 z-order가 전혀 바뀌지 않았다. **이미 닫힌 창 번호로 불러도 성공을 반환하며, 프로세스만 앞으로 세운다.** 최소화된 창도 이 호출로는 복원되지 않는다.

한때 반환값을 믿었다가 창이 올라오지 않는데도 "됐다"고 판정해 연쇄 문제를 냈고, 그래서 제거했다가 사다리(시도 → `hasArrived` 확인 → 다음 단)를 갖춘 뒤 되살렸다. **지금도 이 호출의 반환값은 성공 판정에 쓰지 않는다** — 창이 실제로 맨 앞에 왔는지로만 판정한다.

같은 앱의 창이 함께 올라오는 것을 막는 유일한 수단이라 쓴다. 공개 API로 특정 창을 다른 앱 위로 올리는 방법은 없다 — 앱 활성화뿐이고, 그러면 그 앱의 창이 한 덩어리로 올라온다.

---

## 캡처

### ScreenCaptureKit — 목록에 있어도 캡처가 실패하는 앱이 있다

```
GitHub Desktop  SCK목록 ○  SCK캡처 실패     직접캡처 2448x1364
Telegram        SCK목록 ○  SCK캡처 실패     직접캡처 2940x1844
Slack           SCK목록 ○  SCK캡처 실패     직접캡처 2940x1844
YouTube Music   SCK목록 ○  SCK캡처 실패     직접캡처 2940x1844
그 외 10개       SCK목록 ○  SCK캡처 성공     직접캡처 성공
```

처음 쟀을 때는 GitHub Desktop 하나뿐이었다. **늘어나는 쪽이다** — 목록에 있다는 것이 캡처된다는 뜻이 아니며, 그 간극은 앱마다 다르고 시간이 지나며 벌어진다.

또한 `SCWindow.frame`은 **논리 크기(포인트)** 라 배율이 반영돼 있지 않다. 그대로 캡처하면 Retina에서 절반 해상도가 나온다. 캡처하려면 그 창이 `SCShareableContent` 목록에 올라와 있어야 하는데, 그 목록을 가져오는 데만 수백 ms가 걸린다.

### `CGSHWCaptureWindowList` (SkyLight) — 측정한 모든 창에서 성공했다

창 번호로 곧바로 뜨므로 목록을 거치지 않는다. 배율이 반영된 크기로 나오고, 가려진 창도 내용이 담긴다. 창당 6~35ms(평균 14ms)라 여러 장이면 메인 스레드에서 몰아 하면 안 된다.

### 동시에 찍어도 결과가 같다

비공개 API라 동시 호출이 안전한지 알 수 없어 재 봤다. 창 8개를 순차로 한 번, 동시로 한 번 찍어 크기와 내용 유무를 대조한 결과다.

```
순차  8/8 성공, 내용 있음 8개, 188ms
동시  8/8 성공, 내용 있음 8개,  74ms
두 결과가 같은가: 예
```

**2.5배 빨라지고 결과는 같다.** 자가 진단이 매번 이 대조를 다시 하므로, 시스템이 바뀌어 동시 호출이 깨지면 `아니오 ✗`로 드러난다.

---

## 손접근성

### 창 목록을 물어보는 데 앱마다 6~136ms 든다

`AXUIElementCopyAttributeValue(app, kAXWindows)` 한 번의 소요 시간이다.

```
Code            6.0ms      Slack           7.2ms
Telegram        8.9ms      Finder          8.9ms
YouTube Music   9.0ms      GitHub Desktop  9.9ms
Chrome         10.3ms      카카오톡        10.7ms
Claude         21.6ms      메모           26.4ms
DBeaver       136.0ms   ← Java 기반
```

앱 11개 전체 스캔이 **255ms**이고, 그동안 메인 스레드가 막힌다. AX는 상대 앱이 바쁘면 블록되는 IPC이며 이 프로젝트의 상한은 1초(`AccessibilitySource.messagingTimeoutSeconds`)다. 응답 없는 앱 하나가 스위처를 1초 세울 수 있다는 뜻이다.

### 손잡이는 좀처럼 죽지 않고, 죽어도 다시 찾는 것이 값싸다

앱이 창은 그대로 둔 채 손접근성 노드만 다시 만들면 우리가 쥔 `AXUIElement`가 죽는다(`.invalidUIElement`). 얼마나 흔한지, 다시 찾는 데 얼마나 드는지 쟀다.

```
손잡이 8개 — 살아 있음 8 · 죽음 0 · 앱이 바쁨 0
재획득 비용  중앙값 0.912ms / 최소 0.137 / 최대 2.605 / 합 7.050ms
재획득 실패 0개
```

로그로 본 실제 발생 빈도도 같은 방향이다 — **활성화 15회 중 재획득 0회.**

**드물고**(스냅샷 0/8, 세션 0회) **값싸다**(0.912ms — 창 목록 조회 3.14ms의 1/3).

그래도 다시 찾은 손잡이는 **목록에 돌려준다**(`WindowRegistry.replaceHandle`). 처음에는 그 자리에서 쓰고 버렸는데, 그러면 두 가지가 남는다.

- 같은 창을 다시 골라도 또 죽은 손잡이로 시작한다 — 같은 일을 반복한다
- **그 창에 건 알림이 죽은 element에 걸린 채 남는다**(`observeWindow`) — 제목 변경·최소화·파괴를 놓친다

두 번째가 결정적이다. 재획득만으로는 안 고쳐지고, 활성화 경로 밖의 문제라 눈에 잘 띄지도 않는다. alt-tab도 같은 이유로 되묶는다(`rebindAxElement`).

돌려주려면 **신원이 손잡이와 분리돼 있어야 한다.** 손잡이가 신원이면 갈아 끼우는 순간 그 창이 새 창이 되어 최근 사용순과 발견 순번이 끊긴다. 그래서 `WindowInfo.Identity`를 창 번호 기반으로 옮겼다 — 같은 질문에 답하는 곳을 하나로 두기 위해서다.

자가 진단이 매번 이 값을 다시 재므로, 죽은 손잡이가 흔해지거나 재획득이 비싸지면 그때 드러난다.

### 앱을 옮겨도 권한과 로그인 항목이 이어진다 — 고정 인증서로 서명했다면

`build/AltTeb.app`에서 `/Applications/AltTeb.app`으로 옮긴 직후, 아무것도 다시 주지 않고 잰 값이다 (2026-08-18, macOS 26).

```
화면 기록 권한: 있음
전체 스캔 완료 — 창 13개        ← 손쉬운 사용도 살아 있음
이벤트 탭 시작                  ← 키 입력 감지도 됨
로그인 항목 URL: file:///Applications/AltTeb.app/    ← 스스로 따라 옮겨 감
```

**TCC는 경로만으로 앱을 식별하지 않는다.** 번들 ID와 코드 서명(designated requirement)이 같으면 경로가 바뀌어도 같은 앱으로 본다. `SMAppService` 등록도 번들 ID를 따라간다.

단, **ad-hoc 서명(`codesign -s -`)은 다르다.** 서명이 빌드마다 달라지므로 그때는 권한이 초기화된다 — `Scripts/make-cert.sh`로 고정 인증서를 만들어 쓰는 이유다.

옮긴 뒤에도 시스템 설정 목록에는 옛 경로 항목이 남아 있을 수 있다. 동작에는 영향이 없다.

---

## 앱마다 다른 것

### X로 닫았을 때 창을 남기는 앱과 없애는 앱

```
Claude          id=1275 1470x922 "Claude"     ← 창이 화면 밖으로 갈 뿐 그대로 있음
Slack           id=1619 1470x922 "…Slack"     ← 〃
GitHub Desktop  id=1259 1224x682 "GitHub…"    ← 〃

카카오톡         30px 조각들만 남음             ← 창을 없앰
Finder          30px 조각들만 남음             ← 〃
```

앞의 부류는 창이 남아 있으니 미리보기도 활성화도 그대로 된다. 뒤의 부류는 **시스템 어디에도 찍을 대상이 없다.** 앱 아이콘과 빈 창 표시로 알리고, 선택하면 reopen으로 창을 만든다. 옛 모습을 대신 보여주면 그것이 현재 상태로 읽혀 전환 순간 어긋난다.

### 닫은 직후에는 "정상 크기인데 화면 밖인 창"이 잠시 남는다

위의 30px 조각만 남는 것은 **시간이 지난 뒤의 모습**이다. 닫은 직후를 로그로 잡으면 다르다.

```
활성화 요청: Finder [WindowServer] — "home"
미리보기 자리: 1384,537 926x442     ← 닫히기 전 크기 그대로
[캡처] Finder: 실패 — 창 37353      ← 그런데 그릴 내용이 없다
```

크기가 926x442라 `WindowSelection.isPresentable`(양변 120pt)을 통과해 목록에 잡히고, `frame(of:)`도 자리를 답한다. **캡처만 실패한다.**

세 가지가 서로 다르다는 것이 중요하다.

| 결과 | 뜻 | 앱 |
|---|---|---|
| 캡처 성공 | 그릴 내용이 있다 | Claude 등 |
| `빈 화면` | 찍히긴 하는데 단색이다 | 텔레그램 |
| **`실패`** | **WindowServer에 그릴 내용이 없다** | 카카오톡·Finder 닫은 직후 |

`실패`가 가장 강한 신호다. 그 창은 목록에 있고 자리도 있지만 **사용자에게 보여줄 것이 없다.**

**이 창은 활성화 판정도 막는다.** 앱 열기로 새 창이 떠도 우리가 든 옛 번호는 영영 오지 않는데, 껍데기가 크기 문턱을 넘어 `exists`에 남아 있으면 "아직 안 왔다"가 계속된다. 실제로 Finder에서 창이 멀쩡히 열렸는데 `전환 실패`가 기록됐다. 그래서 **앱 열기 단은 창 번호로 묻지 않는다**(`hasArrived(_:after:)`).

그래서 **미리보기는 보여줄 그림이 있어야만 띄운다**(`WindowPreview.draw`). 자리를 안다고 테두리부터 두르면 닫히기 전 자리를 가리켰다가 사라지고, 확정하면 창은 다른 자리에 열린다. alt-tab도 같은 규칙이다 — `previewSelectedIfNeeded`의 guard가 `thumbnail`을 요구하고, 없으면 `orderOut(nil)`으로 접는다.

alt-tab은 여기에 더해 이런 창을 **목록에서도** 뺀다(`PhantomWindowDetector`). 근거가 CGS의 visible/all 목록 차이라 비공개 API가 둘 더 필요하다. 우리는 목록에는 남기고 미리보기만 접는다 — 확정하면 정상적으로 열리므로 동작에는 문제가 없다.

### 손접근성에 창을 내주는 앱과 내주지 않는 앱

`kAXWindows`로 물었을 때 무엇이 오는지 앱마다 잰 것이다(자가 진단, 2026-08-06). 앞 숫자가 AX가 답한 창 수다.

```
내준다     Chrome 3 · Code 2 · 메모 1 · 카카오톡 1 · Claude 1 · DBeaver 1 · Finder 1 · YouTube Music 1
안 내준다  GitHub Desktop 0 · Telegram 0 · Slack 0
```

**카카오톡과 Finder도 창이 떠 있으면 내준다.** 창을 없애는 앱이라 AX에도 없을 것이라 짐작하기 쉬운데 그렇지 않다 — 없는 것은 **창이 없을 때**뿐이다. 그래서 그 앱들의 창도 AX 핸들을 얻을 수 있고, 창의 생사는 `kAXRole` 한 번으로 물을 수 있다(alt-tab의 `liveness`가 그 방법이며, 그쪽 측정으로 AX element는 닫힘 후 ~20ms에 죽는다).

AX가 0개인 앱은 `WindowServerSource`가 받는다. 그 주석이 한때 카카오톡·Claude를 예로 들고 있었으나 **측정 결과 반대였다.**

---

## 그 밖에 조용히 실패하는 것들

- **`NSCache`는 시스템이 임의로 비운다.** 반드시 남아 있어야 하는 것을 넣으면 되다 말다 한다.
- **`NSStatusItem.isVisible`은 macOS가 UserDefaults(`NSStatusItem VisibleCC Item-0`)에 자동 저장한다.** 코드를 지워도 저장값이 남아 아이콘이 계속 숨겨진다.
- **`GetProcessForPID` 등 일부 심볼은 그 프레임워크가 로드돼 있어야 `dlsym`에 잡힌다.** AppKit을 링크하지 않은 테스트 바이너리에서는 찾지 못한다.
- **macOS는 앱 아이콘에 둥근 마스크와 그림자를 자동으로 씌운다** (macOS 26에서 확인, 2026-08-13). 번들의 `.icns`를 직접 읽으면 마스크 이전의 원본이 나오므로, 정사각형 그림이라면 Dock과 눈에 띄게 달라 보인다. 실제로 설정 창과 Dock이 서로 다른 그림을 보였다. **Dock·Finder와 같은 그림이 필요하면 `NSWorkspace.icon(forFile: Bundle.main.bundlePath)`를 쓴다**(`AppInfo.icon`) — `NSApp.applicationIconImage`도 마스크 이전 값에 가깝다.

---

## 재는 방법

앱 안에서 실제 권한을 가지고 도는 자가 진단이 있다. 별도 바이너리로는 권한이 없어 확인되지 않는다.

```bash
./Scripts/bundle.sh
open -n /Applications/AltTeb.app --args --selftest /tmp/report.txt
```

보고서 맨 앞의 **시스템 동작 확인** 절이 위 계약들을 지금 이 기계에서 검사한다. 여기서 `[실패]`가 나오면 시스템이 바뀐 것이므로, 그 API에 기댄 판정을 다시 봐야 한다.

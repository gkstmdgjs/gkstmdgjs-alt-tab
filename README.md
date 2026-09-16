<div align="center">

<img src="Resources/AppIcon.jpeg" width="120" alt="AltTeb">

# AltTeb

**⌥ Option + Tab** 으로 앱이 아니라 **창 하나하나를** 넘겨요

![macOS](https://img.shields.io/badge/macOS-14+-black?style=flat-square&logo=apple)
![Swift](https://img.shields.io/badge/Swift-6-F05138?style=flat-square&logo=swift&logoColor=white)
![Tests](https://img.shields.io/badge/tests-153-success?style=flat-square)
![License](https://img.shields.io/badge/license-MIT-blue?style=flat-square)

<!-- 스크린샷 자리 — ./Scripts/screenshot.sh 로 찍은 뒤 아래 두 줄의 주석을 벗기세요.
<img src="docs/images/switcher.png" width="760" alt="AltTeb 창 목록">
-->

</div>

<br>

기본 `Command+Tab`은 **앱 단위**예요. 창을 여러 개 띄운 앱에서는 앱으로 먼저 간 다음, 그 안에서 원하는 창을 또 찾아야 하죠.

AltTeb은 열려 있는 **창 전부**를 늘어놓고, 넘기는 동안 선택한 창을 **원래 자리에 겹쳐** 보여줘요.

> 넘기는 동안 실제 창은 건드리지 않아요. 미리보기는 그림일 뿐이라 쭉 훑고 지나가도 창 순서가 흐트러지지 않아요.

<br>

**목차** &nbsp;
[설치](#-설치) ·
[권한](#-권한) ·
[사용법](#-사용법) ·
[설정](#-설정) ·
[업데이트](#-업데이트) ·
[문제 해결](#-문제-해결) ·
[개발](#-개발) ·
[구조](#-구조)

---

## ✨ 기능

|  |  |
|:--|:--|
| **창 단위 전환** | 같은 앱의 창 3개가 목록에도 3개로 나와요 |
| **표시 방식 3가지** | 썸네일 격자 · 큰 앱 아이콘 · 아이콘＋제목 목록 |
| **정렬 3가지** | 최근 사용순 · 최근 생성순 · 이름순 |
| **전환 키 선택** | ⌥ Option · ⌘ Command · ⌃ Control |
| **자리에 겹치는 미리보기** | 선택한 창이 실제 위치에 그대로 떠올라요 |
| **다중 모니터** | 마우스가 있는 화면 또는 활성 창이 있는 화면에 |

---

## 📦 설치

**필요한 것** — macOS 14 이상, Swift 6 툴체인

```bash
swift --version           # 6.x 이상
sw_vers -productVersion   # 14.0 이상
```

**설치**

```bash
git clone https://github.com/gkstmdgjs/gkstmdgjs-alt-tab.git
cd gkstmdgjs-alt-tab
./Scripts/make-cert.sh      # 최초 1회 — 자체 서명 인증서
./Scripts/install.sh        # 빌드 → 서명 → /Applications 설치 → 실행
```

설치하면 **응용 프로그램 · Launchpad · Spotlight**에서 여느 앱처럼 열 수 있어요.

<details>
<summary><code>make-cert.sh</code>를 왜 먼저 돌리나요?</summary>

<br>

건너뛰어도 앱은 실행돼요. `bundle.sh`가 ad-hoc 서명으로 넘어가거든요.

문제는 **그 서명이 빌드할 때마다 달라진다**는 거예요. 그래서 다시 빌드할 때마다 권한이 초기화되고, 매번 시스템 설정에서 다시 켜야 해요.

`make-cert.sh`는 코드 서명용 자체 인증서(`AltTeb Dev`)를 만들어 키체인에 넣어요. 한 번 만들면 이후 빌드가 모두 같은 서명을 쓰니 권한이 유지돼요. 이미 있으면 아무 일도 하지 않아요.

</details>

<details>
<summary><code>.app</code>을 받아서 설치하는 방식은 없나요?</summary>

<br>

**자체 서명한 앱은 인터넷을 거치면 Gatekeeper가 막아요.** 내려받은 파일에는 `com.apple.quarantine` 속성이 붙고, 공증되지 않은 앱은 실행이 거부되면서 *"손상되었기 때문에 열 수 없습니다"* 가 떠요.

공증하려면 Apple Developer Program(연 $99)이 필요해서, **소스만 올리고 각자 빌드하는 방식**을 택했어요. 클론해서 로컬에서 빌드한 앱에는 quarantine이 붙지 않아 그대로 잘 실행돼요.

</details>

---

## 🔐 권한

첫 실행에서 두 가지를 요청해요. 허용한 뒤 앱을 **다시 실행**해야 반영돼요.

| 권한 | 쓰임 | 없으면 |
|:--|:--|:--|
| **손쉬운 사용** | 창 목록을 읽고 Option+Tab을 감지 | 아무것도 동작하지 않아요 |
| **화면 기록** | 썸네일 미리보기를 캡처 | 썸네일만 안 나와요 |

`시스템 설정 › 개인정보 보호 및 보안`에서 켜 주세요. 설정 창에서도 현재 상태를 볼 수 있어요.

---

## ⌨️ 사용법

**⌥ Option을 누른 채 Tab**을 치면 창 목록이 떠요. 키를 **누르고 있는 동안** 목록이 떠 있고, 떼는 순간 전환돼요.

```
⌥ 누른 채 ⇥      다음 창
⌥ 누른 채 ⇧⇥     이전 창
⌥ 떼기           선택한 창으로 전환
Esc              전환하지 않고 닫기
```

마우스도 쓸 수 있어요. 항목 위로 옮기면 선택이 따라오고, 클릭하면 바로 확정돼요.

**메뉴바 아이콘**

| | |
|:--|:--|
| **좌클릭** | 열린 창 목록 — 골라서 바로 전환 |
| **우클릭** | 설정 · 종료 (새 버전이 있으면 맨 위에 알림) |

아이콘을 숨기면 설정 입구가 사라져요. 그때는 AltTeb을 다시 실행하면 설정 창이 열려요.

**창이 없는 앱은?**

실행 중이지만 창을 모두 닫은 앱은 **아이콘과 "열린 창 없음" 점선**으로 나와요. 미리보기는 뜨지 않고(보여줄 그림이 없으니까요), 선택해서 확정하면 그때 창이 열려요.

---

## ⚙️ 설정

메뉴바 아이콘 **우클릭 › 설정…**

**외형**

| 항목 | 값 |
|:--|:--|
| 표시 방식 | 썸네일 / 앱 아이콘 / 제목 목록 |
| 크기 | 작게 / 보통 / 크게 |
| 표시할 화면 | 마우스가 있는 화면 / 활성 창이 있는 화면 |
| 테마 | 시스템 / 밝게 / 어둡게 |

**창 목록**

| 항목 | 값 |
|:--|:--|
| 정렬 | 최근 사용순 / 최근 생성순 / 이름순 |
| 최소화된 창 포함 | 켬 / 끔 |
| 창이 없는 앱 포함 | 켬 / 끔 |

정렬은 **고른 기준 하나만** 적용해요. 최소화된 창을 뒤로 밀거나 하지 않아요 — 그러면 이름순을 골라도 같은 앱이 여기저기 흩어져 보이거든요. 방해되면 위 스위치로 아예 안 보이게 해주세요.

**조작**

| 항목 | 값 |
|:--|:--|
| 전환 키 | ⌥ Option / ⌘ Command / ⌃ Control |
| 선택한 창 미리 보기 | 켬 / 끔 |
| 서서히 나타내기 | 켬 / 끔 |

**일반** — 로그인 시 자동 실행 · 메뉴바 아이콘 표시 · 권한 상태 · 버전과 업데이트

---

## 🔔 업데이트

새 버전이 나오면 메뉴바 아이콘을 **우클릭**했을 때 맨 위에 알림이 생겨요. 누르면 릴리스 페이지가 열려요.

확인 시점은 **앱 시작 30초 뒤 · 그 뒤 한 시간마다 · 설정 창을 열 때**예요. 알림을 꺼도 "지금 확인" 버튼은 언제든 쓸 수 있어요.

알려 주기만 하고 설치하지는 않아요. 갱신은 직접 해주세요.

```bash
git pull
./Scripts/install.sh
```

---

## 🩹 문제 해결

<details>
<summary>Option+Tab을 눌러도 아무 일이 없어요</summary>

<br>

**손쉬운 사용 권한**이 없을 가능성이 높아요. `시스템 설정 › 개인정보 보호 및 보안 › 손쉬운 사용`에서 확인해 주세요. 켜져 있는데도 안 되면 목록에서 한 번 **뺐다가 다시 추가**해 보세요.

로그로도 볼 수 있어요. `이벤트 탭 시작`이 찍혀 있으면 키 입력 감지는 살아 있는 거예요.

```bash
/usr/bin/log show --predicate 'subsystem == "com.local.altteb"' --last 5m --info
```

</details>

<details>
<summary>빌드할 때마다 권한이 초기화돼요</summary>

<br>

`make-cert.sh`를 돌리지 않아 ad-hoc 서명이 붙은 경우예요. 한 번만 돌리고 다시 설치하면 그 뒤로는 유지돼요.

```bash
./Scripts/make-cert.sh
./Scripts/install.sh
```

</details>

<details>
<summary>썸네일이 안 나와요</summary>

<br>

**화면 기록 권한**이 없거나, 그 창을 캡처할 수 없는 경우예요.

후자는 창을 닫은 직후의 앱에서 나타나는데 **의도된 동작이에요.** 보여줄 그림이 없으면 미리보기를 띄우지 않아요 — 어차피 사라질 테두리를 그리면 오히려 헷갈리니까요.

</details>

<details>
<summary>Option+Tab이 두 번 동작해요</summary>

<br>

`build/AltTeb.app`과 `/Applications/AltTeb.app`이 **둘 다 떠 있는 경우**예요. 이벤트 탭이 겹쳐서 그래요.

```bash
pkill -x AltTeb
open /Applications/AltTeb.app
```

</details>

<details>
<summary>아이콘이 옛날 것으로 보여요</summary>

<br>

macOS가 아이콘을 강하게 캐시해요. Dock을 재시작해 주세요.

```bash
killall Dock
```

</details>

---

## 🛠 개발

```bash
swift build                 # 경고 0건을 유지해요
./Scripts/test.sh           # swift test는 동작하지 않아요 (Testing.framework 경로 필요)
./Scripts/install.sh        # 빌드 + 설치 + 실행
./Scripts/install-hooks.sh  # 클론 후 1회 — 커밋 신원 고정
./Scripts/screenshot.sh     # README용 스위처 캡처
```

`swift run`이나 바이너리 직접 실행은 **동작하지 않아요.** 권한이 코드 서명에 묶여 있어 반드시 번들로 실행해야 해요. 실행 위치도 `/Applications` 하나로 두세요.

**자가 진단** — 권한이 필요한 경로는 별도 바이너리로 확인되지 않아, 앱 안에 진단 모드가 있어요. 추측으로 고치기 전에 이것부터 돌려 주세요.

```bash
open -n /Applications/AltTeb.app --args --selftest /tmp/r.txt
```

보고서 맨 앞의 **시스템 동작 확인**이 이 앱이 기대는 macOS 계약을 지금 이 기계에서 검사해요. `[실패]`가 나오면 그 API에 기댄 판정을 다시 봐야 해요.

**로그**

```bash
/usr/bin/log stream --predicate 'subsystem == "com.local.altteb"' --level debug
```

`log show`로는 info 이상만 잡혀요. debug까지 보려면 스트림을 미리 걸어 두고 재현해야 해요.

**새 버전 내기** — 버전은 **git 태그 하나가 정해요.** `Info.plist`는 손대지 않아요.

```bash
./Scripts/release.sh 0.2.0
```

가드(작업 트리·브랜치·semver·중복·직전보다 높은지) → 품질 게이트(경고 0건·테스트 통과) → 태그 → GitHub 릴리스를 한 번에 처리해요.

---

## 🗂 구조

```
Sources/AltTebCore/
├── Windows/       창 목록 · 신원 · 활성화       13파일
├── Switcher/      패널 · 레이아웃 · 미리보기     11파일
├── Preferences/   설정 저장과 UI                 4파일
├── Thumbnails/    캡처와 품질 판정               3파일
├── Updates/       새 버전 확인                   3파일
├── Support/       로그 · 앱 정보 · 자가 진단      5파일
├── Menubar/       상태 항목과 아이콘             2파일
├── Input/         이벤트 탭 · 단축키             2파일
└── Permissions/   TCC 권한 확인                  1파일

Scripts/
├── install.sh        빌드 + 서명 + 설치     ← 평소 쓰는 것
├── release.sh        새 버전
├── bundle.sh         .app 조립 (install.sh가 호출)
├── make-cert.sh      자체 서명 인증서       ← 최초 1회
├── install-hooks.sh  커밋 신원 고정 훅      ← 클론 후 1회
├── make-icon.sh      AppIcon.jpeg → .icns
└── test.sh           테스트
```

**어디부터 볼까요**

| 알고 싶은 것 | 볼 곳 |
|:--|:--|
| 창 목록이 어떻게 만들어지나 | `Windows/WindowRegistry.swift` |
| 전환이 어떻게 일어나나 | `Windows/WindowActivator.swift` |
| 미리보기가 어떻게 뜨나 | `Switcher/WindowPreview.swift` |
| Option+Tab을 어떻게 잡나 | `Input/EventTap.swift` |
| 무엇이 "진짜 창"인가 | `Windows/WindowSelection.swift` |

**문서**

- [docs/verified-system-behaviors.md](docs/verified-system-behaviors.md) — 실제 기계에서 **직접 잰** macOS API 동작
- [docs/alt-tab-macos-gaps.md](docs/alt-tab-macos-gaps.md) — 참고 구현 대비 격차와 판단 근거

## 📜 라이선스

[MIT](LICENSE) — 마음껏 쓰고, 고치고, 나눠 주세요. 저작권 표시만 남겨 주시면 됩니다.

참고 구현인 [alt-tab-macos](https://github.com/lwouis/alt-tab-macos)는 GPL-3.0이지만, 이 프로젝트는 **코드를 가져오지 않았어요.** 그쪽이 먼저 부딪히고 남긴 *동작과 결론*을 참고했고, 그 판단 근거는 [docs/alt-tab-macos-gaps.md](docs/alt-tab-macos-gaps.md)에 적어 두었습니다.

---

<div align="center">

[alt-tab-macos](https://github.com/lwouis/alt-tab-macos)를 참고 구현으로 삼았어요. 많은 도움을 받았습니다 🙏

**⌥ + ⇥**

</div>

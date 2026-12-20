영어 README를 커밋 `a20e5aa`에서 번역했습니다; 내용이 다르면 영어 README가 기준입니다. [영어 README](../../README.md).

# Shramko Goggles Link

> Shramko Goggles Link는 독립적이고 비공식적인 오픈 소스 프로젝트입니다. DJI(SZ DJI Technology Co., Ltd.)나 그 계열사가 만들거나 보증·후원·지원하지 않습니다. DJI, DJI Goggles, DJI Goggles 3, DJI Goggles 2, DJI Goggles Integra, DJI Goggles N3는 해당 소유자의 상표이며, 이 도구가 어떤 고글과 함께 작동하는지 알려 주기 위해서만 여기서 사용합니다.

<img src="../../packaging/icon/shramko-goggles-link.png" alt="Shramko Goggles Link 아이콘: 바이저에 PC 화면이 보이고 USB 케이블이 연결된 고글" width="96" align="right">

**USB 케이블로 PC 화면을 DJI Goggles 3 또는 DJI Goggles Integra에 비추세요 — 고글에서 어떤 FPV 시뮬레이터든 비행할 수 있으며, Goggles 3에서는 헤드 트래킹도 됩니다. 무료 오픈 소스.** HDMI 입력도, 캡처 카드도 필요 없습니다: 런처 하나가 모니터를 고글용 USB 디스플레이로 바꿔 1080p, 최대 100 fps로 전송합니다.

사용자 부분 번역: [Français](README.fr.md) · [Nederlands](README.nl.md) · [Türkçe](README.tr.md) · [Italiano](README.it.md) · [Español](README.es.md) · [简体中文](README.zh-Hans.md) · [Magyar](README.hu.md) · [Polski](README.pl.md).

**[Discord](https://discord.gg/rRDyyAXRv5)에서 이야기하세요:** 질문도 하고, 비행 영상도 보여 주고, 다른 파일럿도 만나 보세요.

**DJI Goggles 3와 DJI Goggles Integra에서 작동합니다.** 많은 파일럿이 Goggles 3(펌웨어 01.00.1300, 1400, 1600)에서 사용하고 있고, Integra에서는 저희와 Canaill51이 실행해 봤습니다(펌웨어 01.09.00.00). 무료 오픈 소스입니다.

Goggles 3에서는 프로그램이 고글 자체의 서비스 모드를 사용해 고글에 작은 수신기를 올립니다. 프로그램을 닫으면 고글이 스스로 DJI 화면으로 돌아갑니다. Integra에서는 고글에 내장된 DJI Virtual Flight 화면을 사용하며 고글에 아무것도 설치하지 않습니다. [작동 방식과 알아 둘 점 →](../warnings.md)

<sub>사용하면 이용 약관에 동의하는 것입니다: 무료 오픈 소스 소프트웨어(AGPL-3.0)이며, 있는 그대로 제공되고 사용에 따른 책임은 사용자에게 있습니다. [이용 약관 →](../warnings.md#terms-of-use)</sub>

**▶ 바로 실행할 수 있는 설치 파일을 내려받고 모든 기능을 확인하세요 → https://drony-bydgoszcz.flyreelstudio.eu/en/dji-goggles/**

**▶ 작동하는 모습 보기 — 35초 데모, PC에 연결한 DJI Goggles 3: https://youtu.be/kaMC9F0RkKg**

[![Shramko Goggles Link 데모: USB로 연결된 DJI Goggles 3 안에 보이는 Windows 데스크톱](https://img.youtube.com/vi/kaMC9F0RkKg/maxresdefault.jpg)](https://youtu.be/kaMC9F0RkKg)

> **상태 (v1.8.1; 변경 사항은 [docs/releases/1.8.1.md](../releases/1.8.1.md); 1.8.0: [docs/releases/1.8.0.md](../releases/1.8.0.md); 1.7.3: [docs/releases/1.7.3.md](../releases/1.7.3.md); 1.7.2: [docs/releases/1.7.2.md](../releases/1.7.2.md); 1.7.1: [docs/releases/1.7.1.md](../releases/1.7.1.md); 1.7.0: [docs/releases/1.7.0.md](../releases/1.7.0.md); 1.6.9: [docs/releases/1.6.9.md](../releases/1.6.9.md); 1.6.8: [docs/releases/1.6.8.md](../releases/1.6.8.md); 1.6.7: [docs/releases/1.6.7.md](../releases/1.6.7.md); 1.6.6: [docs/releases/1.6.6.md](../releases/1.6.6.md); 1.6.5: [docs/releases/1.6.5.md](../releases/1.6.5.md); 1.6.4: [docs/releases/1.6.4.md](../releases/1.6.4.md); 1.6.3: [docs/releases/1.6.3.md](../releases/1.6.3.md); 1.6.2: [docs/releases/1.6.2.md](../releases/1.6.2.md)):** **DJI Goggles 3**와 **DJI Goggles Integra**에서 실제로 작동합니다. Goggles 3에서 빌드된 설치 파일을 마지막으로 완전하게 실제 확인한 것은 1.6.0 때입니다(1대, 펌웨어 01.00.1400, 2026-12-05: 전원을 껐다 켠 뒤 처음부터 창이 3.8초 만에 준비됐고, Start를 눌러 화면이 나오기까지 29초, Stop은 4.3초; 전원을 한 번 껐다 켜는 동안 진행한 연속 테스트와 5분짜리 세션 두 번이 끝난 뒤 고글은 원래 상태로 돌아왔습니다; 자세한 내용은 [docs/releases/1.6.0.md](../releases/1.6.0.md)와 [docs/STATUS.md](../STATUS.md)). 1.6.1 후보 버전은 같은 Goggles 3에서 실행해 프로그램 창 검사를 통과했습니다. Integra: 빌드된 설치 파일이 저희 Integra에서 54-77 fps로 화면을 보여 줬고, Canaill51이 출시된 1.6.5를 자신의 Integra(펌웨어 01.09.00.00)에서 실행했으므로 지원되며 더 이상 실험적이라고 부르지 않습니다. **Goggles 2**는 **실험적** 상태입니다: 창에서 위험 확인 상자를 체크한 뒤 Goggles 화면에서만 시작할 수 있고, 저희가 직접 확인하지는 않았습니다([아래](../../README.md#goggles-integra-and-goggles-2-new-in-150-integra-supported-since-161) 참고). PC 모니터는 USB를 통해 고글 안에 1080p, 50 또는 100 fps로 표시됩니다(1.4.0으로 60초 실행에서 초당 99프레임 전송; 시뮬레이터를 앞에 두면 40-50프레임 수신). Goggles 3에서는 헤드 트래킹이 함께 되고, Integra에서는 되지 않습니다. **Windows 10/11 64비트**가 필요합니다. Goggles 3에는 **DJI 소프트웨어가 필요 없습니다**; Integra와 Goggles 2에는 DJI Assistant 2와 함께 제공되는 DJI USB 드라이버가 필요합니다. AMD와 Intel 그래픽은 저희가 확인하지 않았습니다. 다운로드 파일은 이름에 버전이 들어간 파일 하나입니다, `ShramkoGogglesLink-Setup-<version>.exe`.

> **🍎 macOS (비공식 포트):** Apple의 하드웨어 인코더를 사용해 Mac 화면을 DJI Goggles 3에 미러링하며, 헤드 트래킹과 함께 ~100 fps / 1080p로 보여 줍니다. 베타 패키지 1.6.5가 [다운로드 페이지](https://drony-bydgoszcz.flyreelstudio.eu/en/dji-goggles/)에 있습니다: jonkers71이 Apple 칩이 있는 Mac에서 고글로 확인했고, Intel Mac에서는 확인하지 않았습니다. 설치와 사용법은 **[mac/README.md](../../mac-app/README.md)**에 있습니다. Mac이 있고 도와주고 싶으신가요? [#263](https://github.com/AndriiShramko/shramko-goggles-link/issues/263)은 코드 없이 10분이면 됩니다; 더 많은 작업은 [CONTRIBUTING](../../CONTRIBUTING.md)에 있습니다. 포트 자체는 Apple Silicon(M1 Pro), macOS 15+, Goggles 3 펌웨어 01.00.1600에서 테스트했습니다.

> **🐧 Linux (실험적):** 소스에서 실행하는 런처로, DJI Goggles 3 전용입니다: X11, 그리고 `--capture pipewire`를 사용하는 Wayland. 저희는 고글에서 직접 실행해 보지 않았습니다. 여기서 시작하세요: **[linux/README.md](../../linux-app/README.md)**.

---

## 이런 질문에 답합니다

- **DJI Goggles 3를 PC 모니터로 어떻게 쓰나요?** 고글을 USB 케이블로 PC에 연결하고 Shramko Goggles Link를 실행하세요. 고글을 USB 디스플레이로 만들어 Windows 화면을 고글로 전송합니다 — HDMI도, 캡처 카드도 필요 없습니다.
- **DJI Goggles 3에서 FPV 시뮬레이터를 비행할 수 있나요?** 네. 시뮬레이터(Liftoff, VelociDrone, 저희의 무료 [ShramkoGSFPV](https://github.com/AndriiShramko/ShramkoGSFPV), 또는 화면에 있는 무엇이든)를 실행하면 고글 안에 나타나며, 고글의 헤드 트래킹이 시뮬레이터로 전달됩니다.
- **USB로 연결한 DJI Goggles 3에서 헤드 트래킹까지 되는 PC 화면이 가능한가요?** 네, 이 도구가 지금 하는 일이 정확히 그것입니다: 1080p, ~100 fps, 100 Hz 헤드 트래킹을 opentrack으로 전달합니다.
- **캡처 카드나 고글의 HDMI 포트가 필요한가요?** 아니요. DJI Goggles 3에는 HDMI 입력이 없습니다; 하드웨어로 인코딩한 H.264를 USB 케이블로 바로 전송합니다.
- **DJI Goggles 3의 헤드 트래킹을 PC 게임이나 시뮬레이터에서 받을 수 있나요?** 네 — 고글의 자세(yaw/pitch/roll, 100 Hz)가 opentrack(UDP 4242)으로 전송되므로 둘러볼 수 있습니다.
- **실행하려면 무엇이 필요한가요?** Windows 10/11 64비트와 USB-C 케이블로 연결한 DJI Goggles 3입니다(Integra는 [아래](../../README.md#goggles-integra-and-goggles-2-new-in-150-integra-supported-since-161) 참고). 그 밖에는 아무것도 필요 없습니다: DJI Assistant 2도, 특정 그래픽 카드도 필요 없습니다. 프로그램이 처음 실행할 때 Windows USB 드라이버를 스스로 설정합니다(Windows 확인 한 번).
- **DJI Goggles Integra나 Goggles 2와도 작동하나요?** Integra: 네, 1.6.1부터 지원합니다; 저희 Integra에서 직접 실행해 봤습니다(고글에서 먼저 *More > DJI Virtual Flight*를 여세요; Integra에는 헤드 트래킹이 없습니다). 처음 Start에서 아무것도 안 보이면 Stop을 누른 뒤 Start를 다시 누르세요; 1.6.1이 그런 일을 줄여 줄 것이지만 아직 입증되지는 않았습니다. Goggles 2: 실험적으로만 가능합니다(창에서 위험 확인 상자를 체크한 뒤 Goggles 화면에서 시작), 저희가 직접 확인하지는 않았습니다; [아래](../../README.md#goggles-integra-and-goggles-2-new-in-150-integra-supported-since-161) 참고. N3는 지원되지 않습니다. 소유자는 실험용 도구(기본적으로 꺼져 있음)로 연구를 도울 수 있습니다.
- **Mac이나 Linux에서도 작동하나요?** DJI Goggles 3에서만 됩니다. Mac: 베타 패키지, [mac/README.md](../../mac-app/README.md). Linux: 소스에서 실행하는 실험적 런처, [linux/README.md](../../linux-app/README.md).
- **PC가 USB로 연결된 DJI Goggles 3를 전혀 보지 못하는 이유는 무엇인가요?** 대개 고글이 절전 상태이거나 꺼져 있거나, 케이블을 꽂기 전에 켜져 있었기 때문입니다 — 아래의 [창에 "Waiting for the goggles"라고 표시될 때](../../README.md#the-window-says-waiting-for-the-goggles)를 참고하세요.

## 무엇을 하나요

DJI 고글에는 HDMI 입력이 없어서 보통은 컴퓨터 모니터를 고글에 표시할 수 없습니다. Shramko Goggles Link는 고글을 **PC용 USB 디스플레이**로 만듭니다: 화면을 캡처해 NVIDIA GPU(NVENC)에서 H.264로 인코딩하고 USB 케이블로 고글로 보내면, 고글의 하드웨어 디코더가 렌즈에 띄웁니다. 결과는 시뮬레이터를 비행하기에 충분합니다: 1080p, 초당 50 또는 100프레임이며 고글의 헤드 트래킹은 PC로 다시 전송됩니다. 저희가 측정한 지연과 각 숫자의 의미는 [docs/STATUS.md](../STATUS.md)에 있습니다.

- **런처 하나, 수동 단계 없음.** USB로 고글 모델을 감지해 맞는 경로를 실행합니다.
- **DJI Goggles 3 (실제 확인):** USB 디버그(ADB) root를 통해 고글 안에서 수신기가 실행됩니다; Windows 송신기(`eyepiece-pc`)가 NVENC H.264와 Eyepiece 프로토콜을 스트리밍합니다. root와 주입된 프로세스는 고글 전원을 끌 때까지 유지됩니다; 프로그램이 멈추면 SELinux는 다시 enforcing으로 설정됩니다(또는 복구 단계를 출력합니다); `/vendor/natartos/`와 `/data/local/tmp/`의 파일은 `--uninstall`할 때까지 남습니다. `/system`에는 절대 쓰지 않습니다.
- **DJI Goggles Integra (1.6.1부터 지원)와 Goggles 2 (실험적):** 고글에 내장된 *DJI Virtual Flight* 화면을 통해 작동하며 헤드 트래킹은 없습니다. Integra는 빌드된 설치 파일로 실제 고글에서 실행했습니다; Goggles 2는 기여자 한 명이 이전 코드에서 실행한 것이 전부입니다.
- **헤드 트래킹:** 고글의 방향(100 Hz)이 opentrack(UDP 4242)으로 전달되어 시뮬레이터에서 둘러볼 수 있습니다.
- **저희 FPV 시뮬레이터의 동반 프로그램** — 고글에서 [ShramkoGSFPV](https://github.com/AndriiShramko/ShramkoGSFPV)를 비행하세요.

## 요구 사항

| 요구 사항 | 필요 | 비고 |
|---|---|---|
| Windows 10/11, 64비트 | 예 | 설치 파일 기준. Mac: 베타 패키지, [mac/README.md](../../mac-app/README.md) 참고. Linux: 실험적, 소스에서 실행, [linux/README.md](../../linux-app/README.md) 참고. 둘 다 Goggles 3 전용 |
| 그래픽 카드 | 아무거나 | 다음 순서로 시도: NVIDIA(`h264_nvenc`), AMD(`h264_amf`), Intel(`h264_qsv`), 그다음 프로세서(`libx264`, 60 fps). 실제 테스트: NVIDIA와 프로세서만; AMD와 Intel은 실제 하드웨어에서 아직 시도하지 않음. Integra와 Goggles 2는 NVIDIA 또는 AMD에서만 작동 |
| DJI Assistant 2 | 아니요 | Goggles 3만 해당(Integra와 Goggles 2는 이와 함께 제공되는 USB 드라이버가 필요): 예전 드라이버(`libusb0_dji`), 새 드라이버(`libusb0_device`, 2023년 8월 이후 Assistant) 및 드라이버 없이도 작동합니다: 드라이버가 없으면 처음 실행할 때 Windows 자체 WinUSB 드라이버가 고글에 바인딩됩니다. 시작하기 전에 닫으세요: Assistant가 고글을 붙잡고 있습니다. 1.7.1부터 프로그램은 Assistant가 열려 있는 동안 고글을 건드리지 않습니다: 닫기 전에 물어보고, 열려 있는 Assistant 창을 강제로 끝내지 않습니다. **1.1.0부터 1.7.0까지의 버전은 강제로 닫았습니다: Assistant가 고글 펌웨어를 업데이트하는 중에는 절대 실행하지 마세요** |
| **DJI Goggles 3** | **확인됨** | 화면, 헤드 트래킹, 360 비디오 |
| DJI Goggles Integra | **지원됨** (1.6.1) | 빌드된 설치 파일로 저희 Integra에서 실행; 헤드 트래킹 없음; 고글에서 먼저 *More > DJI Virtual Flight*를 여세요 |
| DJI Goggles 2 | 실험적 | 위험 확인 상자를 체크한 뒤 Goggles 화면에서만 시작(또는 `--experimental-bridge`); 출시된 코드에서 저희가 확인하지 않음; 펌웨어 01.13.00.00은 확인됨, 다른 버전에 대해서는 주장하지 않음 |
| DJI Goggles N3 | 지원되지 않음 | 연구 전용 |
| Android NDK r26+ | 빌드만 | 고글 쪽 수신기를 소스에서 빌드할 때만(Quick start 참고) |

## 창에 "Waiting for the goggles"라고 표시될 때

그러면 Windows가 USB에서 고글을 전혀 보지 못하는 상태이고, PC 쪽에서는 어떤 프로그램도 그것을 바꿀 수 없습니다. 12초가 지나면 창에 무엇이 보이는지(고글이 아닌 DJI 기기, Windows가 식별하지 못한 기기, 이 고글이 전에 이 PC에서 작동한 적이 있는지)와 무엇을 해야 하는지 표시됩니다. 실제 DJI Goggles 3에서 찾은 원인을 가장 흔한 순서로 적으면:

| 무슨 일이 있었나 | PC가 보는 것 | 할 일 |
|---|---|---|
| 고글이 절전 상태이거나 꺼져 있음. 가만히 두면 절전에 들어가고, 10분 동안 절전 상태면 꺼짐 | 아무것도 안 보임 | 고글을 써 보세요; 화면이 계속 어두우면 전원을 켜세요: 전원 버튼을 한 번 누른 뒤, 다시 누르고 2초간 누르세요 |
| 케이블을 꽂기 **전에** 고글을 켜 둔 경우. 그러면 USB-C 포트가 휴대폰용 모드에 머무름 | 고글이 켜져 있고 케이블도 멀쩡한데 아무것도 안 보임 | 케이블을 연결한 상태로 고글을 껐다 다시 켜세요 |
| 고글이 꺼져 있지만 PC에서 충전 중 | 고글이 목록에는 보이지만 아무 응답도 없음 | 전원을 켜세요; 창이 알아서 계속 진행합니다 |
| 충전 전용 케이블, 허브, 느슨하게 꽂힌 플러그 | 아무것도 안 보임, 또는 "Unknown USB Device" | 고글 상자에 들어 있던 USB-C 케이블, PC 본체의 포트를 쓰세요 |

무엇을 어떤 순서로 시작해야 하는 것은 아닙니다: 창은 기다리다가 고글이 나타나면 알아서 진행합니다. 케이블을 뽑았거나 고글을 다시 시작한 뒤에도 화면을 알아서 되살립니다. 이 메시지들은 하드웨어 없이도 읽어 볼 수 있습니다: `python scripts/simulate_waiting.py`.

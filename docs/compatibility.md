# 호환성 및 설치 버전 기록 (Compatibility)

`cli-setup`은 기본적으로 최신 안정 버전을 설치하되, **실제 테스트한 플랫폼·버전 조합과 결과를 이 문서에 기록**합니다.
문제가 발생했을 때 어떤 버전 조합에서 발생했는지 빠르게 추적하기 위한 용도입니다.

> 팁: `bash verify.sh --markdown`을 실행하면 현재 환경의 버전 표를 바로 복사할 수 있습니다.

---

## Cortex 환경 호환성 이력

| 날짜 | Cortex / 사용자 | Ubuntu / Arch | `gh` | `agy` / `codex` | `rust` / `flutter` | `nu` | `zellij` | `hx` | `zoxide` / `yazi` / `sk` / `atuin` | 테스트 결과 / 비고 |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| 2026-12-09 | 구 Cortex (`root`, `/home`) | Ubuntu 24.04 / arm64 | - | - | 1.100.0 / - | 0.117.0 | 0.46.0 | 25.07.1 | 0.9.3 / 26.9.1 / 설치함 / 18.25.0 | 이전 백업 기준 구성 |
| 2026-12-14 | 신규 Cortex (`cortex`, 동적 `$HOME`) | Ubuntu 26.04.1 LTS / arm64 | 2.107.0 | 1.5.30 / 0.177.4 | 1.100.1 / 3.50.3 | 0.117.0 | 0.46.1 | 25.07.1 | 0.11.0 / 26.9.1 / 5.9.0 / 18.28.0 | **13/13 전 도구 통과** (`chatgpt` 제외, `flutter`/`zoxide`/`yazi`/`nushell` ARM64 동적 `override` 적용, `flutter doctor` Linux/Web 통과) |

---

## PC Ubuntu / WSL 환경 호환성 이력

| 날짜 | 플랫폼 | OS / Arch | `gh` | `agy` | `rust` / `flutter` | `nu` | `zellij` | `hx` | `zoxide` / `yazi` / `sk` / `atuin` | 테스트 결과 / 비고 |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| 2026-12-12 | `ubuntu` | Ubuntu 26.04.1 LTS / amd64 | 2.107.0 | 1.5.30 / codex 0.177.3 / chatgpt 26.1209.32027 | 1.100.1 / 3.50.3 | 0.117.0 | 0.46.1 | 25.07.1 | 0.11.0 / 26.9.1 / 5.9.0 / 18.28.0 | 15/15 전 도구 공식 권장 방식 + `flutter doctor` 0 issues + `korean-input` (`ibus-hangul 1.5.5-3`) 통과 *(참고: `ssh`는 `optional` 미검증 상태 — 직접 검증 후 기본 등록 예정)* |
| 2027-01-01 | `wsl` | Ubuntu 26.04.1 LTS / arm64 | 2.108.0 | 1.6.5 / codex 0.180.0 / claude 2.1.358 / opencode 2.6.7 | 1.101.0 / 3.50.4 | 0.118.0 | 0.46.2 | 25.07.1 | 0.11.0 / 26.9.1 / 5.9.0 / 18.29.0 | **WSL `arm64` 20/20 + `install.sh update` + `--shells` 통과** (`chatgpt` 제외, `claude 2.1.358`·`opencode v2.6.7` 공통 상속 + `ssh`/`wsl-network`/`ntfy-server 2.40.0`/`zellij-ntfy 0.2.0`/`wol` `append`, WSL Zellij Web 오버라이드, `flutter` 아키텍처 자동 분기 + 공식 Chrome `arm64` APT) |

---

## Cortex 변경 사항 메모

- **사용자 변경**: 기본 사용자가 `root`에서 `cortex`로 변경됨 (`sudo` 필요 시 `lib/core.sh`의 `run_as_root`가 자동 분기)
- **Ubuntu 업그레이드**: Ubuntu 24.04 → Ubuntu 26.04.1 LTS
- **HOME 경로 및 bind mount**: 모든 설정에서 절대 경로를 하드코딩하지 않고 `$HOME` / `$env.HOME`을 사용하며, `platforms/cortex/dotfiles/bash/platform.bashrc`는 `/home`이 `$HOME`과 동일한 bind mount/심볼릭 링크(`[[ /home -ef "$HOME" ]]`)일 때만 안전하게 `nu()` 경로 정규화를 수행함
- **동적 링크(`glibc`) 및 ARM64 필수 Override**: Cortex는 `LD_PRELOAD`(`libcortex-hook.so`)로 가상 경로(`/home`, `/usr`, `/bin`, `/etc`)를 변환하므로 정적 링크(`musl`) 바이너리는 가상 경로 접근에 실패함. 이에 따라 `platforms/cortex/profile.conf`에서 아래 4개 도구를 `override`함:
  - `flutter`: 공식 `git clone -b stable`로 네이티브 `linux-arm64` Dart SDK(동적 링크) 및 Linux ARM64 툴체인 부트스트랩 (공식 `.tar.xz`/Android `build-tools`는 `x86_64` 전용)
  - `zoxide`: 공식 `cargo install zoxide --locked` (동적 `aarch64-unknown-linux-gnu`)
  - `yazi`: 공식 `sxyazi/yazi` 최신 릴리스 태그 `cargo xtask build` (동적 `yazi`/`ya` + 미리보기 APT 5종)
  - `nushell`: 공식 GitHub Releases `aarch64-unknown-linux-gnu.tar.gz` (Gemfury APT `.deb`는 정적 링크라 `postinst` 실패; `plugin add`는 `libcortex-hook.so` IPC 충돌로 Cortex에서 스킵)
- **샌드박스(`userns`) 제약**: Android 15 커널/Cortex 런타임에서 `unshare`가 `Function not implemented (ENOSYS)`를 반환하므로 `agy`의 샌드박스 기반 `auto` 모드는 Cortex에서 비활성화됨 (`accept-edits` + `/permissions` 조합 권장)

---

## WSL 환경 참고 사항

- **아키텍처 동적 감지 (`amd64` / `arm64` 공용)**: WSL은 호스트 Windows PC에 따라 `amd64` 또는 `arm64`일 수 있으므로 플랫폼에 아키텍처를 고정하지 않고 모든 공통 스크립트가 실행 시점의 시스템 아키텍처를 감지해 설치함.
  - `common/scripts/25-flutter.sh`: `amd64`에서는 공식 `.tar.xz` + Google Chrome + OpenJDK 21 + Android SDK 전체를 설치하고, `arm64`에서는 공식 `git clone -b stable`(네이티브 `linux-arm64` Dart SDK) + Linux Desktop 툴체인 + 공식 Google Chrome `arm64` APT(`deb [arch=arm64]`)를 설치함. (공식 Android SDK `platform-tools`/`build-tools`는 2026년 현재도 Linux `x86_64` 전용이라 `arm64`에서는 자동 스킵)
- **네이티브 Linux 커널**: Cortex와 달리 `LD_PRELOAD` 가상 경로 제약이 없으므로 `zoxide`, `yazi`, `nushell`(`/usr/libexec/nushell` 플러그인 등록 포함) 모두 `common/scripts/` 공통 스크립트 그대로 정상 동작함.
- **Windows IP·포트 공유 (`wsl-network`)**: `platforms/wsl/scripts/70-wsl-network.sh`가 Windows `%USERPROFILE%\.wslconfig`를 자동 백업 후 `networkingMode=mirrored`, `dnsTunneling=true`, `autoProxy=true`, `[experimental] hostAddressLoopback=true`를 병합 설정함. 변경 반영에는 Windows PowerShell/CMD에서 `wsl --shutdown` 후 WSL 재시작이 필요함. (외부 LAN 기기에서 Windows IP로 WSL 포트 인바운드 접속이 필요하면 Windows Defender Hyper-V 방화벽 인바운드 규칙 별도 허용)
- **WSL Zellij Web 오버라이드 (`platforms/wsl/dotfiles/zellij/config.kdl`)**: 신뢰된 TLS 종단 리버스 프록시(예: NAS Reverse Proxy + WebSocket 헤더) 뒤에서 접속하는 구성을 기준으로 `web_server true`, `web_sharing "on"`, `web_server_ip "0.0.0.0"`, `web_server_port 8082`, `dangerously_allow_web_serving_without_a_certificate true`와 `attention`(`track_commands true`)를 WSL 전용으로 활성화함. 최초 접속 전 WSL에서 `zellij web --create-token`으로 1회 토큰 발급 및 Windows Hyper-V 방화벽 TCP 8082 인바운드 허용 필요.
- **자체 호스팅 `ntfy` 서버 (`ntfy-server`) + 양방향 브리지 (`zellij-ntfy 0.2.0`)**:
  - `platforms/wsl/scripts/72-ntfy-server.sh`가 공식 `ntfy` APT 저장소로 서버를 설치하고 `/etc/ntfy/server.yml`을 `:2586`, `behind-proxy: true`, `auth-default-access: "deny-all"`, `enable-login: true`로 구성해 `systemd` 상시 실행함(Android 직접 WebSocket 푸시 지원, `ntfy.sh` 미경유).
  - `platforms/wsl/tools/zellij-ntfy` Rust 브리지가 로컬 `ntfy` 서버(`http://127.0.0.1:2586/<토픽>`)로 `NeedsYou`/`Done`/`Failed` 마크다운 요약 리포트(`Markdown: yes` + `Click: <ZELLIJ_WEB_URL>/<세션>`)를 전송하고, 인증된 스마트폰 입력 메시지를 `<토픽>/json` 스트림으로 받아 허용된 에이전트 패인(`agy`/`codex`)에 `write-chars -p` + Enter로 전달함(`ntfy.sh` 공용 서버나 토큰 미설정 시 자동 차단).
  - `NTFY_BASE_URL`, `NTFY_URL`, `NTFY_TOKEN`, `ZELLIJ_WEB_URL`은 저장소 밖 `~/.config/cli-setup/zellij-ntfy.env`(`chmod 600`)에 로컬 보관.
- **OpenSSH 서버 (`ssh`)**:
  - `common/scripts/65-ssh.sh`가 `openssh-server` 설치 및 `/etc/ssh/sshd_config.d/90-cli-setup.conf` 적용 후 `sshd -t` 검증과 `systemctl daemon-reload && systemctl restart ssh.socket`으로 Ubuntu 24.04+/26.04+ `ssh.socket` 포트를 자동 동기화함.
  - 커스텀 포트는 Git에 넣지 않고 `SSH_PORT=<포트>` 또는 `~/.config/cli-setup/ssh.env`(로컬) / 기존 `sshd_config` 값을 자동 유지함.
  - **WSL**: `append` 기본 포함 (외부 접속 시 Windows Hyper-V 방화벽 TCP 인바운드 + 공유기 포트포워딩 필요).
    - **PC Ubuntu**: 현재 **`optional` (미검증)** 상태 — 사용자가 `bash install.sh --only ssh`로 직접 검증 완료 후 기본 등록으로 승격 예정.
- **Wake-on-LAN 송신 (`wol` on WSL)**:
  - `platforms/wsl/scripts/80-wol.sh`가 공식 APT `wakeonlan`과 `~/.local/bin/wol-wake` 헬퍼를 설치해 WSL2 Mirrored 네트워킹 환경에서 같은 LAN의 원격 PC(예: PC Ubuntu) 전원을 원격으로 켤 수 있게 함.
  - 대상 MAC 주소와 서브넷 브로드캐스트 IP는 저장소에 절대 커밋하지 않고 기기별 `~/.config/cli-setup/wol-hosts.conf`(`chmod 600`)에 로컬 보관(`wol-wake --add <name> <mac> <broadcast_ip>` / `wol-wake <name>`).
- **Claude Code CLI (`claude`, 전 플랫폼 공통)**:
  - `common/packages/tools.conf`에서 `agy` → `codex` → `claude` → `opencode` 순으로 `ubuntu` / `wsl` / `cortex` 전 플랫폼에 공통 상속됨 (`common/scripts/17-claude.sh`, 공식 네이티브 인스톨러 `https://claude.ai/install.sh` → `~/.local/bin/claude`, Node.js 불필요, `amd64`/`arm64` 자동 감지).
  - 인증은 Git에 넣지 않고 최초 `claude` 실행 시 `~/.claude/.credentials.json`에 로컬 보관. *(Cortex 호환성 확인을 위해 설치 후 `file -L` / `ldd` 확인 권장)*
- **OpenCode CLI (`opencode` v2, 전 플랫폼 공통)**:
  - `common/packages/tools.conf`에서 `agy` → `codex` → `opencode` 순으로 `ubuntu` / `wsl` / `cortex` 전 플랫폼에 공통 상속됨 (`common/scripts/18-opencode.sh`, 공식 v2 독립 설치 스크립트 `https://opencode.ai/v2/install --no-modify-path` → `~/.opencode/bin/opencode`).
  - Bash(`cli-setup.bashrc`)·Nushell(`config.nu`) `PATH` 자동 등록, 인증은 Git에 넣지 않고 `opencode auth login` (또는 `bash install.sh --add opencode` / TUI `/connect`)으로 로컬 `~/.local/share/opencode/`에만 보관. *(공식 `aarch64` 바이너리가 `glibc` 동적 링크(`/lib/ld-linux-aarch64.so.1`, `libc.so.6`)임을 `file -L`/`ldd`로 확인 — Cortex `LD_PRELOAD` 환경에서도 별도 `override` 없이 호환)*

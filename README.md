# cli-setup

**Cortex(Android Ubuntu 26.04 ARM64), PC Ubuntu, WSL** 어디서나 **동일한 CLI 개발 환경과 설정을 빠르게 재현하고 지속적으로 최신화**하기 위한 개인 환경 구축·운영 저장소입니다.

## 프로젝트 배경 및 목표

- **잦은 초기화·포맷 대응**: Cortex 업데이트/재설치나 PC Ubuntu·WSL 포맷 시 매번 개발 환경을 수동으로 다시 잡는 시간을 없앱니다.
- **최소 부트스트랩**: 완전히 초기화된 환경에서 **`git`과 `curl`만 있으면, 나머지 CLI 도구와 설정이 자동 감지 후 그대로 구성**됩니다.
- **멀티 플랫폼 일관성**: `Ubuntu`, `WSL`, `Cortex` 모두 동일한 `bash install.sh` 한 줄로 자동 플랫폼 감지 → 사전 병합 → 설치 → 검증까지 완료합니다.
- **살아있는 최신 환경 유지**: 특정 시점에 고정된 스크립트가 아닙니다. OS 업그레이드, Cortex 런타임 변경, 사용하는 도구 목록 변화에 맞춰 **항상 최신 안정 버전 + 공식 권장 방식**으로 스크립트·dotfiles·문서를 계속 업데이트합니다.
- **에이전트 기반 환경 운영**: 이 저장소를 다루는 에이전트(`agy`, `codex` 등)는 [AGENTS.md](AGENTS.md) 지침에 따라 현재 시스템의 **환경 구축·운영 관리자**로 동작합니다.

---

## 현재 검증 현황

| 플랫폼 | OS / 아키텍처 | 기본 설치 결과 | 비고 |
| :--- | :--- | :--- | :--- |
| **`ubuntu`** | Ubuntu 26.04.1 LTS / `amd64` | **15/15 통과** *(2026-12-12)* | `flutter doctor` 전 항목(Linux/Web/Android) + `korean-input` + 선택 모듈 `wol`, `ssh`(미검증) |
| **`cortex`** | Ubuntu 26.04.1 LTS / `arm64` | **13/13 통과** *(2026-12-14)* | `chatgpt` 제외, `flutter`·`zoxide`·`yazi`·`nushell` 동적(`glibc`) ARM64 `override` + `ldd` 자동 검증 |
| **`wsl`** | Ubuntu 26.04.1 LTS / `arm64` | **20/20 통과** *(2027-01-01)* | `chatgpt` 제외, `claude`/`opencode` 공통 상속 + `ssh`/`wsl-network`/`ntfy-server`/`zellij-ntfy`/`wol` `append`, `amd64`/`arm64` 동적 감지 |

자세한 버전 기록은 [docs/compatibility.md](docs/compatibility.md)를 참고하세요.

---

## 핵심 아키텍처 (U-Boot `.dtsi` / `.dts` 방식)

U-Boot/Linux Device Tree에서 공통 파일(`.dtsi`)을 상속하고 보드별 파일(`.dts`)에서 필요한 부분만 덮어쓰는 것처럼, **공통 정의(`common/`)**를 기본으로 두고 **플랫폼별 차이(`platforms/<platform>/`)만 Override**합니다.

```text
common/ (.dtsi 역할)              platforms/<platform>/ (.dts 역할)
  공통 도구 · 설치 스크립트 · 설정   ──▶   ubuntu / wsl / cortex 별 차이만 정의
                                              │
                                              ▼  [설치 전 사전 병합]
                                   최종 실행 계획 확정 후 설치 · 검증
```

> **왜 설치 전에 먼저 병합할까요?**  
> 공통 항목을 무작정 먼저 설치한 뒤 수정하는 방식이 아니라, `common`과 `platform`을 **미리 병합**해 최종 계획을 확정합니다. 덕분에 Cortex에서 지원하지 않는 GUI 앱은 사전에 제외(`disable`)하고, 정적 링크(`musl`) 충돌이 발생하는 도구는 처음부터 동적 링크(`glibc`) `override`로 깔끔하게 설치할 수 있습니다.

### 플랫폼 Override 정책 5가지

| 정책 | 동작 | 사용 예 |
| :--- | :--- | :--- |
| **`inherit`** | 공통 설치 방식과 설정을 그대로 사용 *(기본값)* | 대부분의 공통 CLI 도구 |
| **`override`** | 특정 플랫폼에 맞게 설치 방법이나 검증 규칙 교체 | Cortex의 `flutter`, `zoxide`, `yazi`, `nushell` |
| **`disable`** | 해당 플랫폼에서 지원하지 않는 프로그램을 설치 전 제외 | Cortex/WSL의 `chatgpt` |
| **`append`** | 해당 플랫폼에만 필요한 도구 및 설정을 기본 설치에 추가 | Ubuntu 한글 입력(`korean-input`) |
| **`optional`** | 기본 `install.sh`에서는 제외하고 `--with <tool>` 또는 `--only <tool>`로 선택 설치 | Ubuntu 서버 Wake-on-LAN(`wol`) |

플랫폼별 상세 비교표는 [platforms/README.md](platforms/README.md)를 참고하세요.

---

## 디렉터리 구조

```text
cli-setup/
├── AGENTS.md               # 에이전트(agy/codex)용 환경 구축·운영 관리자 지침
├── README.md               # 프로젝트 전체 개요 및 빠른 시작
├── install.sh              # 전체/개별 설치 진입점 (자동 플랫폼 감지 → 병합 → 설치 → 검증)
├── verify.sh               # 설치 결과·동적 링크·버전 검증 (--markdown 지원)
├── lib/
│   ├── core.sh             # 플랫폼/아키텍처 감지, GitHub Releases, 동적 링크 검사, 백업, 버전 기록
│   ├── resolver.sh         # Common + Platform 사전 병합 엔진
│   ├── local_config.sh     # --add 대화형 로컬 민감정보 등록 (셸 히스토리/Git 미저장)
│   └── updater.sh          # update 최신 버전 병렬 점검 및 업데이트 대상 선별 업그레이드
├── common/                 # [.dtsi] 모든 플랫폼 공통 정의
│   ├── packages/
│   │   ├── tools.conf      # 공통 도구 목록 (설치 순서 및 검증 명령)
│   │   └── apt-base.txt    # 공통 기본 APT 패키지 (git, curl, jq, rg, fd, xz 등 11종)
│   ├── scripts/
│   │   ├── 00-base.sh      # 기본 디렉터리, APT 패키지, fd 링크, Bash 통합 설정
│   │   ├── 10-gh.sh        # GitHub CLI (gh) - 공식 APT 저장소
│   │   ├── 15-agy.sh       # Google Antigravity CLI (agy) - 공식 스크립트 + Ubuntu AppArmor 프로파일
│   │   ├── 16-codex.sh     # OpenAI Codex CLI (codex) - 공식 독립 스크립트 + Ubuntu AppArmor 프로파일
│   │   ├── 17-claude.sh    # Anthropic Claude Code CLI (claude) - 공식 네이티브 설치 스크립트 (전 플랫폼 공통)
│   │   ├── 18-opencode.sh  # OpenCode CLI (opencode v2) - 공식 독립 설치 스크립트 (전 플랫폼 공통)
│   │   ├── 17-chatgpt.sh   # ChatGPT Desktop GUI - 공식 .deb (WSL/Cortex 제외)
│   │   ├── 20-rust.sh      # Rust (rustup, rustc, cargo) + build-essential
│   │   ├── 25-flutter.sh   # Flutter SDK + Linux Desktop + Web + Android SDK (Cortex는 ARM64 override)
│   │   ├── 30-helix.sh     # Helix (hx) - 공식 Pre-built 바이너리 + runtime
│   │   ├── 35-zoxide.sh    # Zoxide - 공식 설치 스크립트 + ~/.zoxide.nu (Cortex는 Cargo 동적 override)
│   │   ├── 40-skim.sh      # Skim (sk) - 공식 APT 저장소
│   │   ├── 45-yazi.sh      # Yazi (yazi, ya) - 공식 APT + 미리보기 5종 (Cortex는 소스 동적 override)
│   │   ├── 50-atuin.sh     # Atuin - 공식 인스톨러 + ~/.atuin/init.nu (Bash/Nu Ctrl+R)
│   │   ├── 55-nushell.sh   # Nushell (nu) - 공식 APT + config.nu/env.nu (Cortex는 GNU 릴리스 override)
│   │   ├── 60-zellij.sh    # Zellij - 공식 GNU 릴리스 바이너리 + config.kdl + zellij-smart
│   │   └── 65-ssh.sh       # OpenSSH Server (sshd) - APT + drop-in + ssh.socket 동기화 (WSL 기본, Ubuntu optional 미검증)
│   └── dotfiles/
│       ├── bash/           # cli-setup.bashrc (PATH, EDITOR=hx, zoxide, atuin, zellij-smart)
│       ├── nushell/        # config.nu, env.nu
│       └── zellij/         # config.kdl, zellij-smart
├── platforms/              # [.dts] 플랫폼별 Override (요약: platforms/README.md)
│   ├── README.md           # 플랫폼별 정책 비교표 및 Override 가이드
│   ├── ubuntu/             # PC Ubuntu Override (70-korean-input.sh, optional 80-wol.sh)
│   ├── wsl/                # WSL Override (chatgpt disable, ssh, wsl-network, ntfy-server, zellij-ntfy, wol)
│   └── cortex/             # Android Cortex ARM64 Override (상세: platforms/cortex/README.md)
│       ├── README.md       # Cortex 동적 링크(LD_PRELOAD), bind mount, 키바인딩 운영 가이드
│       ├── profile.conf    # chatgpt disable + flutter/zoxide/yazi/nushell override
│       ├── dotfiles/bash/  # platform.bashrc (/home bind mount -ef 감지 + nu() 경로 정규화)
│       └── scripts/        # 25-flutter.sh, 35-zoxide.sh, 45-yazi.sh, 55-nushell.sh
├── docs/
│   ├── installation.md     # 설치 및 실행 가이드
│   ├── configuration.md    # Override 정책 및 새 도구 추가 방법
│   ├── compatibility.md    # 플랫폼·OS별 호환성 및 설치 버전 기록
│   ├── recovery.md         # 완전 재설치, 백업 및 복구 가이드
│   └── troubleshooting.md  # 알려진 이슈 및 해결 방법 (Cortex 제약 포함)
└── .gitignore              # 인증 정보·키·히스토리 커밋 방지
```

---

## 완전 초기화 후 빠른 시작

새로 포맷한 Ubuntu/WSL 또는 방금 재설치한 Cortex(`cortex` 사용자, Ubuntu 26.04 ARM64)에서 아래 순서대로 실행합니다. `install.sh`가 현재 플랫폼을 **자동 감지**하므로 별도 `--platform` 옵션이 필요 없습니다.

```bash
# 1. 최초 필수 도구(git, curl) 설치 (이미 있으면 생략)
sudo apt update && sudo apt install -y git curl   # root 환경은 sudo 생략 가능

# 2. GitHub 저장소 클론
git clone https://github.com/ucarong/cli-setup.git
cd cli-setup

# 3. 현재 플랫폼에 병합된 설치 계획 미리보기 (변경 없음)
bash install.sh --plan

# 4. 전체 설치 및 자동 검증
bash install.sh

# 5. PATH 및 셸 설정 반영 + 기기별 최초 로그인 및 Atuin 동기화 (인증 정보는 Git에 저장하지 않음)
source ~/.bashrc
gh auth login
agy
codex login                       # SSH 환경에서는: codex login --device-auth
atuin login -u <사용자명> && atuin sync   # 자체 서버는 ~/.config/atuin/config.toml의 sync_address 설정
```

### 자주 쓰는 명령

```bash
# 업데이트 가능한 도구 확인 및 선별 업그레이드 (권장)
bash install.sh update                # 전체 도구 최신 버전 확인 → 표 출력 → 업데이트 대상만 업그레이드
bash install.sh update --check        # 업데이트 가능 목록만 조회 (변경 없음)
bash install.sh update -y             # 확인 프롬프트 없이 업데이트 대상 자동 업그레이드
bash install.sh update flutter        # 특정 도구만 확인 후 업그레이드

# 특정 도구만 개별 설치 / 선택(optional) 모듈 설치 / 강제 업그레이드
bash install.sh --only zellij
bash install.sh --only wol            # Ubuntu 선택 모듈(Wake-on-LAN)만 실행
bash install.sh --with wol            # 전체 기본 설치 + 선택 모듈(wol) 함께 실행
bash install.sh --only helix --upgrade
bash install.sh --upgrade

# 다른 플랫폼 병합 계획 시뮬레이션 (변경 없음)
bash install.sh --platform ubuntu --plan
bash install.sh --platform cortex --plan
bash install.sh --platform wsl --plan

# Zellij 자동 시작을 잠시 끄고 일반 Bash로 진입하고 싶을 때
CLI_SETUP_NO_ZELLIJ=1 bash

# 민감정보·로컬 전용 설정 추가 (셸 히스토리에 남지 않는 대화형 숨김 입력, mode 600)
bash install.sh --add list            # 등록 가능한 항목 및 설정 상태 확인
bash install.sh --add opencode        # OpenCode CLI 로그인/API 키 등록 (opencode auth login)
bash install.sh --add zellij-ntfy     # ntfy URL/토큰 및 Zellij Web URL 등록
bash install.sh --add wol             # 원격 PC MAC/브로드캐스트 IP 로컬 등록

# WSL에서 원격 PC Wake-on-LAN 목록 조회 및 전원 켜기
wol-wake --list
wol-wake ubuntu

# 설치 검증, Bash/Nushell 양쪽 셸 동등성 검증 및 호환성 문서용 Markdown 표 출력
bash verify.sh
bash verify.sh --shells
bash verify.sh --markdown
```

---

## 기본 포함 도구 및 연동 설정

| 도구 | 설치 방식 (공통 `common/` vs `cortex` Override) | 적용되는 주요 설정 |
| :--- | :--- | :--- |
| **`base`** | APT (`git`, `curl`, `jq`, `ripgrep`, `fd-find`, `file`, `xz-utils` 등 11종) | `~/.local/bin/fd` 링크, `~/.config/cli-setup/bashrc` 연결, `EDITOR`/`VISUAL`/`GIT_EDITOR="hx"` |
| **`gh`** | GitHub 공식 APT 저장소 (`amd64`/`arm64`) | 최신 안정 버전 (`GH_VERSION` 롤백 지원) |
| **`agy`** | 공식 설치 스크립트 (`~/.local/bin/agy`) | `~/.local/bin` `PATH` 자동 등록, Ubuntu 24.04+/26.04+ AppArmor `userns` 프로파일 자동 관리 |
| **`codex`** | OpenAI 공식 독립 설치 스크립트 (`~/.local/bin/codex`) | Node.js 불필요 (`amd64`/`arm64`), Ubuntu AppArmor `userns` 프로파일 자동 관리 |
| **`claude`** | Anthropic 공식 네이티브 설치 스크립트 (`https://claude.ai/install.sh`) | `~/.local/bin/claude` (Node.js 불필요, `amd64`/`arm64` 전 플랫폼 공통), 인증은 `claude` 최초 실행 시 `~/.claude/.credentials.json` 로컬 보관 |
| **`opencode`** | 공식 v2 독립 설치 스크립트 (`https://opencode.ai/v2/install`, `--no-modify-path`) | `~/.opencode/bin/opencode` (`amd64`/`arm64`, 전 플랫폼 공통), Bash/Nushell `PATH` 자동 등록, 인증은 `opencode auth login` 또는 `/connect`로 로컬 보관 |
| **`chatgpt`** | OpenAI 공식 Linux `.deb` (자동 APT 저장소 등록) | ChatGPT Desktop GUI *(WSL/Cortex에서는 `disable`)* |
| **`rust`** | 공식 `rustup` (`https://sh.rustup.rs`) + `build-essential` | 최신 `stable` 툴체인 (`rustc`, `cargo`, `rustfmt`, `clippy`) |
| **`flutter`** | **공통 (`amd64`/`arm64` 자동 분기)**:<br>• `amd64`: 공식 `.tar.xz` + Chrome + Android SDK + Linux 툴체인<br>• `arm64`: 공식 `git clone -b stable` + Chrome `arm64` APT + Linux 툴체인<br>**Cortex (`override`)**: `git clone -b stable` + `dart` 동적 링크(`ldd`) 검증 | `~/development/flutter` 자동 `PATH` 등록, `amd64`/`arm64`별 `verify.sh` 조건 자동 분기 |
| **`helix`** | 공식 Pre-built `.tar.xz` (`~/.local/bin/hx`, 동적 링크) | `~/.config/helix/runtime` 자동 동기화 |
| **`zoxide`** | **공통**: 공식 설치 스크립트 (`~/.local/bin/zoxide`)<br>**Cortex (`override`)**: 공식 `cargo install zoxide --locked` (동적 `glibc`) | Bash/Nushell 공유 DB(`~/.local/share/zoxide`), `~/.zoxide.nu` 자동 생성 (`yazi` 이전 설치) |
| **`skim`** | Skim 공식 APT 저장소 (`skim-rs.github.io/skim/apt`, 동적 `glibc`) | 최신 `sk` 퍼지 검색 도구 |
| **`yazi`** | **공통**: 공식 APT 저장소 + 미리보기 5종<br>**Cortex (`override`)**: 공식 최신 태그 `cargo xtask build` (동적 `yazi`/`ya`) + 미리보기 5종 | 미리보기 패키지(`ffmpeg`, `7zip`, `poppler-utils`, `imagemagick`, `resvg`) |
| **`atuin`** | 공식 인스톨러 (`~/.atuin/bin/atuin`, `aarch64-unknown-linux-gnu` 동적) | Bash `eval` + Nushell `~/.atuin/init.nu` (`Ctrl+R`) 자동 생성 |
| **`nushell`** | **공통**: 공식 Gemfury APT 저장소<br>**Cortex (`override`)**: 공식 GitHub Releases `aarch64-unknown-linux-gnu.tar.gz` | `buffer_editor="hx"`, `PATH`, Zoxide/Atuin 연동 *(Cortex `nu()` `/home` 정규화 포함)* |
| **`zellij`** | 공식 Pre-built GNU 바이너리 (`~/.local/bin/zellij`) | `unlock-first` + `locked` 모드, `scrollback_editor="hx"`, `zellij-smart` 자동 연결 *(WSL은 `dotfiles/zellij/config.kdl` 오버라이드로 Web 서버 `0.0.0.0:8082` + `attention` 추적 활성화)* |
| **`korean-input`** | *(Ubuntu 전용 `append`)* APT `ibus-hangul` + `ko_KR.UTF-8` + GNOME `gsettings` | 영어 UI·홈 폴더 유지 + 한영키(오른쪽 Alt)/한자키(오른쪽 Ctrl) 매핑 |
| **`wol`** | **Ubuntu (`optional`)**: `ethtool` + Netplan drop-in(`/etc/netplan/90-cli-setup-wol.yaml`) 수신 설정<br>**WSL (`append`)**: APT `wakeonlan` + `~/.local/bin/wol-wake` 송신 헬퍼 | Ubuntu는 재부팅 후에도 유지되는 WoL(`g`) 수신, WSL은 로컬 `~/.config/cli-setup/wol-hosts.conf`(Git 미포함)에 호스트를 등록해 원격 PC 전원 기동 |
| **`ssh`** | *(WSL `append` / Ubuntu `optional` 미검증)* APT `openssh-server` + `/etc/ssh/sshd_config.d/90-cli-setup.conf` | Ubuntu 24.04+/26.04+ `ssh.socket` 포트 자동 동기화 *(커스텀 포트는 `~/.config/cli-setup/ssh.env` 또는 `SSH_PORT`로 로컬 분리; Ubuntu는 직접 검증 후 기본 등록 예정)* |
| **`wsl-network`** | *(WSL 전용 `append`)* Windows `%USERPROFILE%\.wslconfig` 안전 병합 | Mirrored Networking (`networkingMode=mirrored`, `dnsTunneling`, `autoProxy`, `hostAddressLoopback`) — Windows와 IP·포트 공유 |
| **`ntfy-server`** | *(WSL 전용 `append`)* 공식 `ntfy` APT 저장소 + `/etc/ntfy/server.yml` + `systemd` | 자체 호스팅 푸시 서버 (`:2586`, `behind-proxy: true`, `auth-default-access: deny-all`, Android WebSocket 직접 푸시) |
| **`zellij-ntfy`** | *(WSL 전용 `append`)* 내장 Rust 브리지(`platforms/wsl/tools/zellij-ntfy`) + `systemd --user` | Zellij `NeedsYou`/`Done`/`Failed` 마크다운 요약 푸시 + 인증 기반 양방향 메시지 입력(`@agy`/`@codex`/`/status`) *(설정은 `~/.config/cli-setup/zellij-ntfy.env` 로컬 분리)* |

> 모든 스크립트와 설정은 `$HOME` / `$env.HOME`을 동적으로 사용하며, Cortex의 `LD_PRELOAD`(`libcortex-hook.so`)·`/home` bind mount 특성까지 반영해 Ubuntu 26.04, WSL, Cortex 모두에서 충돌 없이 동작합니다. Cortex 세부 운영 사항은 [platforms/cortex/README.md](platforms/cortex/README.md)를 참고하세요.

---

## 운영 및 유지보수 원칙

1. **최신 버전 우선 + 최신 기준 업데이트**: 버전을 고정하지 않고 최신 안정 버전을 설치합니다. 최신 버전에서 호환성 문제가 생기면 버전을 묶어두기보다 최신 버전에 맞게 스크립트/설정을 수정해 GitHub에 Push합니다. *(긴급 복구가 필요할 때만 `<TOOL>_VERSION=...`으로 임시 버전 지정 가능)*
2. **실제 설치 버전 및 실행 로그 기록**: 설치 시 `~/.local/state/cli-setup/installed-versions.tsv`에 버전이 자동 기록되고, 전체 실행 로그는 `~/.local/state/cli-setup/logs/latest.log`에 저장됩니다. 테스트 결과는 [docs/compatibility.md](docs/compatibility.md)에 남겨 OS/Cortex 업데이트 시 원인 추적을 쉽게 합니다.
3. **멱등성 및 안전성**: `install.sh`는 여러 번 실행해도 불필요한 재설치나 중복 백업 없이 안전하게 통과하며, 기존 사용자 설정을 덮어쓰기 전에 `~/.cli-setup-backups/<timestamp>/`에 자동 백업합니다.
4. **인증 정보 분리**: SSH 개인키, GitHub/NAS 인증 정보, LLM API Key, Atuin 히스토리, 에이전트 대화 기록·토큰은 절대 저장소에 포함하지 않고 기기별로 별도 관리합니다.

---

## 구축 로드맵

- [x] **1단계**: `cli-setup` 프로젝트 초기화 + Common/Platform 병합 엔진 + `base`, `gh`, `agy`
- [x] **2단계**: Nushell 설치 및 기존 설정 반영 (Cortex 동적 `HOME`·`gnu` 릴리스 처리 포함)
- [x] **3단계**: Zellij 설치 및 `config.kdl` + `zellij-smart` 자동 세션 관리
- [x] **4단계**: Helix(`hx`) 및 `runtime` 설치, 기본 에디터 통합
- [x] **5단계**: Yazi, Skim, Zoxide, Atuin 설치 및 Bash/Nushell 공유 연동
- [x] **6단계 (진행 중)**: Rust + Flutter 개발 환경 구축 완료 (Ubuntu `amd64` + Cortex `arm64`) / Python 개발 환경 확장 예정
- [x] **7단계**: Codex CLI + Claude Code CLI (`claude`) + OpenCode CLI (`opencode` v2) 공통 구성 완료
- [ ] **8단계**: FFmpeg 및 영상 편집 환경 확장
- [ ] **9단계**: 3D 에셋 제작 환경
- [x] **10단계**: Ubuntu 26.04(15/15) · Cortex 26.04 ARM64(13/13) · WSL 26.04 ARM64(19/19) 전 플랫폼 전체 설치·멱등성 검증 완료

---

## 관련 문서

- [AGENTS.md](AGENTS.md) — 에이전트용 환경 구축·운영 관리자 지침
- [platforms/README.md](platforms/README.md) — 플랫폼별 정책 비교표 및 Override 가이드
- [platforms/cortex/README.md](platforms/cortex/README.md) — Android Cortex ARM64 전용 운영 가이드
- [docs/installation.md](docs/installation.md) — 설치 및 실행 가이드
- [docs/configuration.md](docs/configuration.md) — Override 정책 및 새 도구 추가 절차
- [docs/compatibility.md](docs/compatibility.md) — 플랫폼·버전별 호환성 테스트 기록
- [docs/recovery.md](docs/recovery.md) — 완전 재설치, 백업 및 복구 가이드
- [docs/troubleshooting.md](docs/troubleshooting.md) — 알려진 이슈 및 해결 방법

# cli-setup

**Cortex(Android Ubuntu 26.04 ARM64), PC Ubuntu, WSL** 어디서나 **동일한 CLI 개발 환경과 설정을 빠르게 재현**하기 위한 개인 환경 구성 저장소입니다.

## 프로젝트 배경 및 목표

- **잦은 초기화·포맷 대응**: Cortex 업데이트/재설치나 PC Ubuntu·WSL 포맷 시 매번 개발 환경을 수동으로 다시 잡는 시간을 없앱니다.
- **최소 부트스트랩**: 완전히 초기화된 환경에서 **`git`만 설치하고 이 저장소를 연결하면, 나머지 CLI 도구와 설정이 그대로 구성**되도록 합니다.
- **멀티 플랫폼 일관성**: `Ubuntu`, `WSL`, `Cortex` 모두 동일한 CLI 작업 경험을 유지하되, 플랫폼별 차이나 미지원 프로그램은 깔끔하게 분리해 관리합니다.
- **항상 최신 상태 유지**: 프로그램 버전을 고정하지 않고 설치 시점의 최신 안정 버전을 사용합니다. 실제 설치된 버전만 기록해 두고, 최신 버전에서 문제가 생기면 **최신 버전에 맞게 스크립트·설정을 업데이트해 GitHub에 Push**함으로써 저장소 자체를 항상 최신으로 유지합니다.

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
> 공통 항목을 무작정 먼저 설치한 뒤 수정하는 방식이 아니라, `common`과 `platform`을 **미리 병합**해 최종 계획을 확정합니다. 덕분에 Cortex 등에서 지원하지 않는 프로그램은 설치를 시도하기 전에 사전에 제외(`disable`)할 수 있습니다.

### 플랫폼 Override 정책 5가지

| 정책 | 동작 | 사용 예 |
| :--- | :--- | :--- |
| **`inherit`** | 공통 설치 방식과 설정을 그대로 사용 *(기본값)* | 대부분의 공통 CLI 도구 |
| **`override`** | 특정 플랫폼에 맞게 설치 방법이나 설정 일부 변경 | 플랫폼별 바이너리/설정 경로가 다른 경우 |
| **`disable`** | 해당 플랫폼에서 지원하지 않는 프로그램을 설치 전 제외 | Cortex/WSL에서 제외할 데스크톱 전용 도구 |
| **`append`** | 해당 플랫폼에만 필요한 도구 및 설정을 기본 설치에 추가 | Ubuntu 한글 입력(`korean-input`) 등 |
| **`optional`** | 기본 `install.sh`에서는 제외하고 `--with <tool>` 또는 `--only <tool>`로 선택 설치 | Ubuntu 서버 Wake-on-LAN(`wol`) 등 |

---

## 디렉터리 구조

```text
cli-setup/
├── install.sh              # 전체/개별 설치 진입점 (병합 → 설치 → 검증)
├── verify.sh               # 설치 결과 및 버전 검증 (--markdown 지원)
├── lib/
│   ├── core.sh             # 플랫폼/아키텍처 감지, GitHub Release 다운로드, 백업, 버전 기록
│   └── resolver.sh         # Common + Platform 사전 병합 엔진
├── common/                 # [.dtsi] 모든 플랫폼 공통 정의
│   ├── packages/
│   │   ├── tools.conf      # 공통 도구 목록 (설치 순서 및 검증 명령)
│   │   └── apt-base.txt    # 공통 기본 APT 패키지 (git, curl, jq, rg, fd, xz 등)
│   ├── scripts/
│   │   ├── 00-base.sh      # 기본 디렉터리, APT 패키지, fd 링크, Bash 통합 설정
│   │   ├── 10-gh.sh        # GitHub CLI (gh) - 공식 APT 저장소
│   │   ├── 15-agy.sh       # Google Antigravity CLI (agy) - 공식 설치 스크립트
│   │   ├── 16-codex.sh     # OpenAI Codex CLI (codex) - 공식 독립 설치 스크립트
│   │   ├── 17-chatgpt.sh   # ChatGPT Desktop GUI - 공식 .deb (WSL/Cortex 제외)
│   │   ├── 20-rust.sh      # Rust (rustup, rustc, cargo) + build-essential
│   │   ├── 25-flutter.sh   # Flutter SDK + Linux Desktop + Web(Chrome) + Android SDK (Cortex는 ARM64 override)
│   │   ├── 30-helix.sh     # Helix (hx) - 공식 Pre-built 바이너리 + runtime
│   │   ├── 35-zoxide.sh    # Zoxide - 공식 설치 스크립트 + ~/.zoxide.nu (yazi 이전 설치)
│   │   ├── 40-skim.sh      # Skim (sk) - 공식 APT 저장소
│   │   ├── 45-yazi.sh      # Yazi (yazi, ya) - 공식 APT 저장소 + 미리보기 패키지 5종
│   │   ├── 50-atuin.sh     # Atuin - 공식 인스톨러 + ~/.atuin/init.nu (Bash/Nu Ctrl+R)
│   │   ├── 55-nushell.sh   # Nushell (nu) - 공식 APT 저장소 + config.nu / env.nu
│   │   └── 60-zellij.sh    # Zellij - 공식 릴리스 바이너리 + config.kdl + zellij-smart
│   └── dotfiles/
│       ├── bash/           # cli-setup.bashrc (PATH, EDITOR=hx, zoxide, atuin, zellij-smart)
│       ├── nushell/        # config.nu, env.nu
│       └── zellij/         # config.kdl, zellij-smart
├── platforms/              # [.dts] 플랫폼별 Override
│   ├── ubuntu/             # PC Ubuntu Override (70-korean-input.sh: 영어 홈 폴더 + ibus-hangul)
│   ├── wsl/                # WSL Override
│   └── cortex/             # Android Cortex Override (동적 HOME 정규화 + flutter/zoxide/yazi/nushell 동적 override)
├── docs/
│   ├── installation.md     # 설치 및 실행 가이드
│   ├── configuration.md    # Override 정책 및 새 도구 추가 방법
│   ├── compatibility.md    # 플랫폼·Cortex 버전별 호환성 및 설치 버전 기록
│   ├── recovery.md         # 완전 재설치, 백업 및 복구 가이드
│   └── troubleshooting.md  # 알려진 이슈 및 해결 방법
└── .gitignore              # 인증 정보·키·히스토리 커밋 방지
```

---

## 완전 초기화 후 빠른 시작

새로 포맷한 Ubuntu/WSL 또는 방금 재설치한 Cortex(`cortex` 사용자, Ubuntu 26.04 등)에서 아래 순서대로 실행합니다.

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
codex login                       # SSH 환경에서는: codex login --device-auth
atuin login -u <사용자명> && atuin sync   # 기존 히스토리 동기화 (자체 서버는 ~/.config/atuin/config.toml의 sync_address 설정)
agy
```

### 자주 쓰는 명령

```bash
# 특정 도구만 개별 설치 / 선택(optional) 모듈 설치 / 최신 버전으로 업그레이드
bash install.sh --only zellij
bash install.sh --only wol            # Ubuntu 선택 모듈(Wake-on-LAN)만 실행
bash install.sh --with wol            # 전체 기본 설치 + 선택 모듈(wol) 함께 실행
bash install.sh --only helix --upgrade
bash install.sh --upgrade

# Zellij 자동 시작을 잠시 끄고 일반 Bash로 진입하고 싶을 때
CLI_SETUP_NO_ZELLIJ=1 bash

# 설치 검증 및 호환성 문서용 Markdown 표 출력
bash verify.sh
bash verify.sh --markdown
```

---

## 기본 포함 도구 및 연동 설정

| 도구 | 설치 방식 (`amd64` / `arm64`, 공식 권장 기준) | 적용되는 주요 설정 |
| :--- | :--- | :--- |
| **`base`** | APT (`git`, `curl`, `jq`, `ripgrep`, `fd-find`, `file`, `xz-utils` 등) | `~/.local/bin/fd` 링크, `~/.config/cli-setup/bashrc` 연결, `EDITOR`/`VISUAL`/`GIT_EDITOR="hx"` |
| **`gh`** | GitHub 공식 APT 저장소 | 최신 안정 버전 (`GH_VERSION` 롤백 지원) |
| **`agy`** | 공식 설치 스크립트 (`~/.local/bin/agy`) | `~/.local/bin` `PATH` 자동 등록 |
| **`codex`** | OpenAI 공식 독립 설치 스크립트 (`~/.local/bin/codex`) | Node.js 불필요 (`amd64`/`arm64` 지원) |
| **`chatgpt`** | OpenAI 공식 Linux `.deb` (자동 APT 저장소 등록) | ChatGPT Desktop GUI *(WSL/Cortex에서는 `disable`)* |
| **`rust`** | 공식 `rustup` (`https://sh.rustup.rs`) + `build-essential` | 최신 `stable` 툴체인 (`rustc`, `cargo`, `rustfmt`, `clippy`) |
| **`flutter`** | 공식 안정 릴리스 (`~/development/flutter`) + Chrome + Android SDK + Linux 툴체인 *(Cortex는 `git clone -b stable` ARM64 `override`)* | Ubuntu: `flutter doctor` 전 항목 / Cortex: `linux-arm64` Dart SDK + Linux/Web 타겟 |
| **`helix`** | 공식 Pre-built `.tar.xz` (`~/.local/bin/hx`) | `~/.config/helix/runtime` 자동 동기화 |
| **`zoxide`** | 공식 설치 스크립트 (`~/.local/bin/zoxide`) | Bash/Nushell 공유 DB(`~/.local/share/zoxide`), `~/.zoxide.nu` 자동 생성 (`yazi` 이전 설치) |
| **`skim`** | Skim 공식 APT 저장소 (`skim-rs.github.io/skim/apt`) | 최신 `sk` 퍼지 검색 도구 |
| **`yazi`** | Yazi 공식 APT 저장소 (`yazi-rs.github.io/builds`) | `yazi`/`ya` + 공식 미리보기 패키지(`ffmpeg`, `7zip`, `poppler-utils`, `imagemagick`, `resvg`) |
| **`atuin`** | 공식 인스톨러 (`~/.atuin/bin/atuin`) | Bash `eval` + Nushell `~/.atuin/init.nu` (`Ctrl+R`) 자동 생성 |
| **`nushell`** | Nushell 공식 APT 저장소 (`apt.fury.io/nushell`) | `buffer_editor="hx"`, `PATH`, Zoxide/Atuin 연동, 공식 플러그인 자동 등록 |
| **`zellij`** | 공식 Pre-built 바이너리 (`~/.local/bin/zellij`) | `unlock-first` + `locked` 모드, `scrollback_editor="hx"`, `zellij-smart` 자동 연결 |
| **`korean-input`** | *(Ubuntu 전용 `append`)* APT `ibus-hangul` + `ko_KR.UTF-8` + GNOME `gsettings` | 영어 UI·홈 폴더 유지 + 한영키(오른쪽 Alt)/한자키(오른쪽 Ctrl) 매핑 |
| **`wol`** | *(Ubuntu 전용 `optional`)* `ethtool` + Netplan drop-in(`/etc/netplan/90-cli-setup-wol.yaml`) | 재부팅 후에도 유지되는 Wake-on-LAN(`g`) 설정 (`--only wol` 또는 `--with wol`) |

> 모든 스크립트와 설정은 `$HOME` / `$env.HOME`을 동적으로 사용하므로, Cortex의 변경된 사용자(`root` → `cortex`)와 변경된 `HOME` 경로, Ubuntu 24.04/26.04, WSL 모두에서 경로 충돌 없이 동작합니다.

---

## 운영 및 유지보수 원칙

1. **최신 버전 우선 + 최신 기준 업데이트**: 버전을 고정하지 않고 최신 안정 버전을 설치합니다. 최신 버전에서 호환성 문제가 생기면 버전을 묶어두기보다 최신 버전에 맞게 스크립트/설정을 수정해 GitHub에 Push합니다. *(긴급 복구가 필요할 때만 `<TOOL>_VERSION=...`으로 임시 버전 지정 가능)*
2. **실제 설치 버전 및 실행 로그 기록**: 설치 시 `~/.local/state/cli-setup/installed-versions.tsv`에 버전이 자동 기록되고, 전체 실행 로그는 `~/.local/state/cli-setup/logs/latest.log`에 저장됩니다. 테스트 결과는 [docs/compatibility.md](docs/compatibility.md)에 남겨 OS/Cortex 업데이트 시 원인 추적을 쉽게 합니다. 각 설치 스크립트 상단에는 공식 권장 방식 검증 날짜(`Last Verified`)를 명시합니다.
3. **멱등성 및 안전성**: `install.sh`는 여러 번 실행해도 안전하며, 기존 사용자 설정 파일을 덮어쓰기 전에 `~/.cli-setup-backups/<timestamp>/`에 자동 백업합니다.
4. **인증 정보 분리**: SSH 개인키, GitHub/NAS 인증 정보, LLM API Key, Atuin 히스토리, 에이전트 대화 기록·토큰은 절대 저장소에 포함하지 않고 기기별로 별도 관리합니다.

---

## 구축 로드맵

- [x] **1단계**: `cli-setup` 프로젝트 초기화 + Common/Platform 병합 엔진 + `base`, `gh`, `agy`
- [x] **2단계**: Nushell 설치 및 기존 설정 반영 (Cortex 동적 `HOME` 처리 포함)
- [x] **3단계**: Zellij 설치 및 `config.kdl` + `zellij-smart` 자동 세션 관리
- [x] **4단계**: Helix(`hx`) 및 `runtime` 설치, 기본 에디터 통합
- [x] **5단계**: Yazi, Skim, Zoxide, Atuin 설치 및 Bash/Nushell 공유 연동
- [ ] **6단계**: Rust, Python 개발 환경 확장
- [ ] **7단계**: OpenCode, Codex 및 PC LLM 연결
- [ ] **8단계**: FFmpeg 및 영상 편집 환경
- [ ] **9단계**: 3D 에셋 제작 환경
- [ ] **10단계**: 전체 환경 재설치 및 복원 검증

자세한 가이드는 [docs/installation.md](docs/installation.md), [docs/configuration.md](docs/configuration.md), [docs/recovery.md](docs/recovery.md)를 참고하세요.

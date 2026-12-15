# platforms/cortex/ — Android Cortex Terminal (Ubuntu ARM64) 운영 가이드

이 디렉터리는 **Android Cortex Terminal (Ubuntu 26.04 LTS / `arm64`)** 환경에서 `cli-setup`이 안정적으로 동작하도록 하는 플랫폼 Override 모음입니다.

---

## 1. Cortex 환경의 핵심 제약과 해결 구조

### ① `LD_PRELOAD`(`libcortex-hook.so`)와 동적 링크(`glibc`) 필수
Cortex는 `LD_PRELOAD`로 `/home`, `/usr`, `/bin`, `/etc` 같은 가상 Linux 경로를 `/data/user/0/org.cortex.terminal/files/cortex/...`로 변환합니다.

- **동적 링크(`glibc`) 바이너리**: 동적 링커(`/lib/ld-linux-aarch64.so.1`)를 거치므로 `libcortex-hook.so`가 정상 로드되어 가상 경로와 외부 명령 실행이 모두 동작합니다.
- **정적 링크(`musl`) 바이너리**: `LD_PRELOAD`가 무시되므로 `/home`, `/usr`, `/bin/bash` 접근이 `No such file or directory`로 실패합니다.

따라서 공식 ARM64 기본 배포본이 정적 링크이거나 `x86_64` 전용인 4개 도구를 [profile.conf](profile.conf)에서 `override`하고, `verify.sh` 단계에서도 `ldd`로 동적 링크 여부를 자동 검증합니다.

| 도구 | Cortex Override 스크립트 | 교체 이유 및 설치 방식 |
| :--- | :--- | :--- |
| **`flutter`** | [scripts/25-flutter.sh](scripts/25-flutter.sh) | 공식 Linux `.tar.xz`/Android `build-tools`가 `x86_64` 전용 → 공식 `git clone -b stable`로 네이티브 `linux-arm64` Dart SDK(동적) + Linux ARM64 툴체인 구성 |
| **`zoxide`** | [scripts/35-zoxide.sh](scripts/35-zoxide.sh) | 공식 ARM64 프리빌트가 정적 `musl`이라 `/home`에서 실패 → 공식 `cargo install zoxide --locked` 동적 빌드 |
| **`yazi`** | [scripts/45-yazi.sh](scripts/45-yazi.sh) | 공식 APT `.deb` 및 GitHub 릴리스가 정적 `musl`이라 외부 명령/미리보기 충돌 → 최신 태그 `cargo xtask build` 동적 빌드 + 미리보기 APT 5종 |
| **`nushell`** | [scripts/55-nushell.sh](scripts/55-nushell.sh) | Gemfury APT `.deb`가 정적 `musl`이라 `postinst` 실패 → 공식 GitHub Releases `aarch64-unknown-linux-gnu.tar.gz` 동적 바이너리 사용 |
| **`chatgpt`** | `disable` | 데스크톱 GUI 전용 앱이므로 설치 전 제외 |

### ② `/home` bind mount 정규화 ([dotfiles/bash/platform.bashrc](dotfiles/bash/platform.bashrc))
Cortex에서 `/home`과 `$HOME`(`/data/user/0/org.cortex.terminal/files/cortex/home`)은 심볼릭 링크가 아닌 **bind mount**입니다.
- `platform.bashrc`는 `[[ /home -ef "$HOME" ]]`(device:inode 비교)로 동일 디렉터리 여부를 판별합니다.
  - **Zellij 새 탭/패인 Bash 프롬프트 보정**: Zellij가 새 탭을 열 때 가상 경로(`/home/...`)를 `PWD`로 물려받아 Bash `\w` 프롬프트가 `~` 대신 `/home/...`로 표시되는 현상을 방지하기 위해, 대화형 셸 시작 시 `/home/...`를 `$HOME/...`로 자동 정규화합니다.
  - **Nushell 실행 보정**: `nu` 실행 시 안전하게 `HOME=/home`으로 정규화합니다.
- `lib/core.sh`의 `deploy_dotfile()`도 `-ef` 비교를 사용해 재실행 시 불필요한 중복 백업을 방지합니다.

---

## 2. Cortex 실사용 팁 및 알려진 제약

- **Android 물리 `Esc` 키 대신 `Ctrl + [` 사용**: Android/태블릿 키보드에서 물리 `Esc` 키를 누르면 Android 뒤로가기로 인식되어 Cortex 창이 닫힐 수 있습니다. 터미널 표준 `ESC`(`0x1B`)와 완전히 동일한 **`Ctrl + [`** 를 사용하면 Helix, Zellij, Bash/Nushell 어디서나 안전하게 `Esc`로 동작합니다.
- **`agy` 샌드박스(`auto` 모드) 및 내부 셸 실행 제약**:
  - Android 15 커널/Cortex 런타임에서 `unshare`가 `ENOSYS`를 반환하므로 `agy`의 샌드박스 기반 `auto` 모드는 비활성화됩니다 (`Shift+Tab`의 `accept-edits` + `/permissions` 조합 권장).
  - Android SELinux W^X 정책으로 인해 `agy` 내부 Go 실행 엔진의 직접 셸 실행은 `permission denied`가 발생하므로, 코드/스크립트 수정과 로그 분석은 `agy`에서 하고 `bash install.sh` / `git` 명령은 Cortex 터미널에서 직접 실행합니다.
- **Nushell 플러그인(`plugin add`)**: Cortex의 `libcortex-hook.so`와 `nu-plugin` stdio IPC가 충돌하므로 `55-nushell.sh`에서는 자동 `plugin add`를 스킵합니다. (`nu` 본체, 외부 명령 파이프, `zoxide`/`atuin` 연동은 정상 동작)

---

## 3. 빠른 검증 명령

```bash
cd ~/cli-setup
bash install.sh --plan     # Cortex 병합 계획 확인 (13개 도구, chatgpt 제외)
bash install.sh            # 전체 설치 또는 멱등성 재검증
bash verify.sh             # 13개 도구 존재 + 동적 링크(ldd) 일괄 검증
```

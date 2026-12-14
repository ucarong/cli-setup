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
| 2026-12-12 | `ubuntu` | Ubuntu 26.04.1 LTS / amd64 | 2.107.0 | 1.5.30 / codex 0.177.3 / chatgpt 26.1209.32027 | 1.100.1 / 3.50.3 | 0.117.0 | 0.46.1 | 25.07.1 | 0.11.0 / 26.9.1 / 5.9.0 / 18.28.0 | 15/15 전 도구 공식 권장 방식 + `flutter doctor` 0 issues + `korean-input` (`ibus-hangul 1.5.5-3`) 통과 |
| - | `wsl` | 확인 예정 | 대기 | 대기 | 대기 | 대기 | 대기 | 대기 | 대기 | 초기 구성 대기 |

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

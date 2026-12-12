# 호환성 및 설치 버전 기록 (Compatibility)

`cli-setup`은 기본적으로 최신 안정 버전을 설치하되, **실제 테스트한 플랫폼·버전 조합과 결과를 이 문서에 기록**합니다.
문제가 발생했을 때 어떤 버전 조합에서 발생했는지 빠르게 추적하기 위한 용도입니다.

> 팁: `bash verify.sh --markdown`을 실행하면 현재 환경의 버전 표를 바로 복사할 수 있습니다.

---

## Cortex 환경 호환성 이력

| 날짜 | Cortex / 사용자 | Ubuntu / Arch | `gh` | `agy` | `nu` | `zellij` | `hx` | `yazi` / `sk` / `zoxide` / `atuin` | 테스트 결과 / 비고 |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| 2026-12-09 | 구 Cortex (`root`, `/home`) | Ubuntu 24.04 / arm64 | - | - | 0.117.0 | 설치함 | 설치함 | APT/설치 확인 | 이전 백업 기준 구성 |
| - | 신규 Cortex (`cortex`, 동적 `$HOME`) | Ubuntu 26.04 / arm64 | 검증 예정 | 검증 예정 | 검증 예정 | 검증 예정 | 검증 예정 | 검증 예정 | `cli-setup` 전체 검증 예정 |

---

## PC Ubuntu / WSL 환경 호환성 이력

| 날짜 | 플랫폼 | OS / Arch | `gh` | `agy` | `nu` | `zellij` | `hx` | `yazi` / `sk` / `zoxide` / `atuin` | 테스트 결과 / 비고 |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| - | `ubuntu` | 확인 예정 | 대기 | 대기 | 대기 | 대기 | 대기 | 대기 | 초기 구성 대기 |
| - | `wsl` | 확인 예정 | 대기 | 대기 | 대기 | 대기 | 대기 | 대기 | 초기 구성 대기 |

---

## Cortex 변경 사항 메모

- **사용자 변경**: 기본 사용자가 `root`에서 `cortex`로 변경됨 (`sudo` 필요 시 `lib/core.sh`의 `run_as_root`가 자동 분기)
- **Ubuntu 업그레이드**: Ubuntu 24.04 → Ubuntu 26.04
- **HOME 경로 변경**: 모든 설정에서 절대 경로(`/root`, `/home`, `/data/user/0/...`)를 하드코딩하지 않고 `$HOME` / `$env.HOME`을 사용하며, `platforms/cortex/dotfiles/bash/platform.bashrc`는 `/home`이 실제로 `$HOME`과 같은 디렉터리를 가리킬 때만 안전하게 `nu()` 경로 정규화를 수행함

# platforms/ — 플랫폼별 Override (`.dts` 계층)

`platforms/<platform>/` 디렉터리는 `common/`(`.dtsi`)의 공통 정의 위에 **플랫폼별 차이만 선언**하는 계층입니다.
`install.sh`는 실행 전 `lib/resolver.sh`로 `common/packages/tools.conf`와 `platforms/<platform>/profile.conf`를 사전 병합해 최종 계획을 확정합니다.

## 플랫폼별 디렉터리

- **[`ubuntu/`](ubuntu/profile.conf)**: PC Ubuntu Desktop / Server (`amd64`)
  - 공통 도구 전체 상속 + `korean-input`(`append`) + `wol`(`optional`) + `ssh`(`optional`, 미검증 — 직접 검증 후 기본 등록 예정)
- **[`wsl/`](wsl/profile.conf)**: Windows Subsystem for Linux (`amd64` / `arm64` 동적 감지)
  - `chatgpt` 제외(`disable`), `ssh` + `wsl-network` + `ntfy-server` + `zellij-ntfy` + `wol` + `agy-companion`(`agy-go`) `append`, `dotfiles/zellij/config.kdl` 오버라이드, 나머지 공통 도구 상속
- **[`cortex/`](cortex/README.md)**: Android Cortex Terminal (Ubuntu 26.04 `arm64`)
  - `chatgpt` 제외(`disable`), `flutter`·`zoxide`·`yazi`·`nushell` 동적 링크(`glibc`) ARM64 `override`
  - 자세한 Cortex 운영 사항은 [cortex/README.md](cortex/README.md) 참고

---

## 플랫폼별 도구 정책 비교표

| 도구 | `ubuntu` | `wsl` | `cortex` |
| :--- | :--- | :--- | :--- |
| `base` | `inherit` | `inherit` | `inherit` |
| `gh` | `inherit` | `inherit` | `inherit` |
| `agy` | `inherit` | `inherit` | `inherit` |
| `codex` | `inherit` | `inherit` | `inherit` |
| `chatgpt` | `inherit` | **`disable`** | **`disable`** |
| `rust` | `inherit` | `inherit` | `inherit` |
| `flutter` | `inherit` | `inherit` | **`override`** (`git clone -b stable` ARM64) |
| `helix` | `inherit` | `inherit` | `inherit` |
| `zoxide` | `inherit` | `inherit` | **`override`** (`cargo install --locked`) |
| `skim` | `inherit` | `inherit` | `inherit` |
| `yazi` | `inherit` | `inherit` | **`override`** (`cargo xtask build` 최신 태그) |
| `atuin` | `inherit` | `inherit` | `inherit` |
| `nushell` | `inherit` | `inherit` | **`override`** (GitHub `aarch64-unknown-linux-gnu`) |
| `zellij` | `inherit` | `inherit` (`config.kdl` WSL 오버라이드) | `inherit` |
| `korean-input` | **`append`** | - | - |
| `wol` | **`optional`** (`--with wol`, 수신 설정) | **`append`** (`wakeonlan` + `wol-wake`, 송신) | - |
| `ssh` | **`optional`** *(미검증 — 검증 후 기본 등록)* | **`append`** (`65-ssh.sh`) | - |
| `wsl-network` | - | **`append`** (`.wslconfig` mirrored) | - |
| `ntfy-server` | - | **`append`** (공식 APT `:2586` `deny-all`) | - |
| `zellij-ntfy` | - | **`append`** (Rust 양방향 브리지 + `systemd --user`) | - |
| `agy-companion` | - | **`append`** (OpenCode Go 프록시 + `agy-go`) | - |

---

## Override 규칙 요약

각 플랫폼 디렉터리는 아래 파일들로 구성됩니다.

- `profile.conf`: 도구별 정책 선언 (`inherit` | `override` | `disable` | `append` | `optional`)
- `packages.conf`: 공통 APT 패키지(`common/packages/apt-base.txt`)에 `+패키지` 추가 또는 `-패키지` 제외
- `scripts/`: `override` / `append` / `optional` 전용 설치 스크립트
- `dotfiles/`: `deploy_layered_dotfile()` 사용 시 `common/dotfiles/`보다 우선 적용되는 플랫폼 전용 설정 파일

변경 후에는 반드시 다른 플랫폼에 영향이 없는지 `--plan`으로 회귀 점검합니다:

```bash
bash install.sh --platform ubuntu --plan
bash install.sh --platform cortex --plan
bash install.sh --platform wsl --plan
```

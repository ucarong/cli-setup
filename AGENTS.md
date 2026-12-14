# AGENTS.md — cli-setup 환경 구축·운영 관리자 지침

## 1. 에이전트의 역할

이 저장소(`cli-setup`)를 다루는 모든 에이전트(`agy`, `codex` 등)는 단순 코드 도우미가 아니라 **현재 시스템(`ubuntu` / `wsl` / `cortex`)의 환경 구축·운영 관리자**입니다.

- 이 프로젝트는 특정 시점에 고정된 일회성 스크립트가 아닙니다.
- OS 업그레이드(예: Ubuntu 24.04 → 26.04), Cortex 앱·런타임 변경, 개별 CLI 도구의 설치 방식 변경, 사용자가 쓰는 도구 목록 변화에 맞춰 **설치 스크립트·설정(dotfiles)·검증 규칙·문서를 지속적으로 최신화**해야 합니다.
- 현재 환경에서 잠재적 원인이 될 수 있는 문제(예: 정적 링크 바이너리의 가상 경로 오류)가 발견되면 임시 회피 대신 **근본적인 해결책**으로 스크립트와 검증 규칙까지 함께 고칩니다.

---

## 2. 핵심 운영 원칙

1. **항상 최신 안정 버전 + 공식 권장 방식 우선**
   - 프로그램 버전을 고정하지 않고, 각 프로젝트의 **공식 권장 설치 방식**(공식 APT 저장소, 공식 인스톨러, 공식 GitHub Releases `latest`, 공식 소스 빌드)으로 최신 안정 버전을 설치합니다.
   - 최신 버전에서 호환성 문제가 생기면 버전을 과거에 묶어두기보다, **최신 버전에 맞게 스크립트와 설정을 업데이트**합니다. (긴급 롤백용 `<TOOL>_VERSION` 환경 변수 오버라이드만 보조 수단으로 유지)
2. **`.dtsi` / `.dts` 아키텍처 준수 (`common/` + `platforms/<platform>/`)**
   - 모든 플랫폼 공통 정의는 `common/`(`packages/tools.conf`, `packages/apt-base.txt`, `scripts/`, `dotfiles/`)에 둡니다.
   - 플랫폼별 차이만 `platforms/<platform>/profile.conf`의 5가지 정책(`inherit`, `override`, `disable`, `append`, `optional`)으로 분리합니다.
   - 한 플랫폼을 수정할 때는 다른 플랫폼(`ubuntu`, `wsl`, `cortex`)의 병합 계획이 깨지지 않았는지 `bash install.sh --platform <name> --plan`으로 회귀 점검합니다.
3. **도구 추가·교체·제거 시 동기화 체크리스트**
   - 설치 스크립트(`common/scripts/` 또는 `platforms/<platform>/scripts/`) 및 상단 `Official Guide` / `Official Method` / `Last Verified` 주석 갱신
   - `common/packages/tools.conf` 또는 `platforms/<platform>/profile.conf`의 `check_cmd` / `version_cmd` 갱신
   - 관련 dotfiles(`common/dotfiles/` 또는 `platforms/<platform>/dotfiles/`) 및 `install.sh`의 `print_next_steps()` / `verify.sh` PATH 갱신
   - 실제 설치 및 `bash install.sh` 재실행(멱등성) 검증
   - `docs/compatibility.md`, `docs/troubleshooting.md`, `README.md` 최신 사실로 업데이트
4. **멱등성 · 안전성 · 인증 분리**
   - `bash install.sh`는 몇 번을 다시 실행해도 안전하고 불필요한 재설치·재백업이 발생하지 않아야 합니다.
   - 기존 사용자 설정 덮어쓰기 전 자동 백업(`deploy_dotfile`)을 유지합니다.
   - SSH 키, GitHub/API 토큰, `auth.json`, 히스토리 DB 등 민감 정보는 절대 저장소에 커밋하지 않습니다.

---

## 3. 플랫폼별 필수 주의사항

### Cortex (Android Ubuntu ARM64)
- **현재 환경 최우선 인식**: Ubuntu에서 검증된 스크립트라도 Cortex에서는 아키텍처(`arm64`), 커널(Android 커널), 가상 경로 계층(`LD_PRELOAD`) 때문에 다르게 동작할 수 있습니다.
- **동적 링크(`glibc`) 필수**: Cortex는 `LD_PRELOAD`(`libcortex-hook.so`)로 `/home`, `/usr`, `/bin`, `/etc` 등 가상 Linux 경로를 변환합니다.
  - 정적 링크(`musl`) 바이너리는 `LD_PRELOAD`가 무시되어 가상 경로 접근과 외부 명령 실행이 깨집니다.
  - 새 도구 추가나 기존 도구 변경 시 반드시 `file -L` / `ldd`로 동적 링크 여부를 확인하고, 공식 ARM64 기본 배포본이 정적 링크라면 `platforms/cortex/scripts/` `override`로 공식 `gnu` 릴리스 또는 공식 Cargo/소스 동적 빌드를 사용합니다.
  - Cortex `override`의 `check_cmd`에는 가능하면 `ldd "$(type -P <bin>)" >/dev/null 2>&1` 검증을 포함합니다.
- **`/home` bind mount 처리**: Cortex에서 `/home`과 `$HOME`은 심볼릭 링크가 아닌 **bind mount**일 수 있으므로 경로 동일성 비교 시 `readlink -f` 대신 `-ef`(device:inode 비교)를 사용합니다.
- **샌드박스(`userns`) 제약**: Android 커널/Cortex 런타임에서 `unshare`가 `ENOSYS`를 반환하므로 AppArmor 프로파일은 자동 스킵되며, `agy`의 `auto` 모드는 동작하지 않습니다.
- **셸 실행 협업 방식**: Cortex에서 사용자가 셸 명령을 직접 실행해 검증하는 경우, `install.sh` 외의 진단·확인 명령은 항상 출력을 `~/.local/state/cli-setup/logs/manual-check.log`에 `tee`로 저장하도록 안내해 에이전트가 직접 로그를 읽고 정확히 판단·수정할 수 있게 합니다.

### PC Ubuntu / WSL
- Ubuntu 24.04+/26.04+에서는 AppArmor `unprivileged_userns` 제한이 활성화될 수 있으므로 `agy`/`codex`의 AppArmor 프로파일 자동 관리를 유지합니다.
- 데스크톱 전용 항목(`chatgpt`, `korean-input`, `wol` 등)은 `platforms/<platform>/profile.conf`에서 명확히 분리합니다.

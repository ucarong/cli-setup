# 설정 및 Override 구조 (Configuration)

`cli-setup`은 Device Tree(`.dtsi` + `.dts`)와 같은 방식으로 **공통(Common) 정의와 플랫폼(Platform) Override를 설치 전에 병합**합니다.

## 1. 플랫폼 자동 감지 우선순위

`lib/core.sh`의 `detect_platform()`은 다음 순서로 플랫폼을 판별합니다.

1. `--platform <name>` 옵션 또는 `CLI_SETUP_PLATFORM` 환경 변수 지정 시 해당 값 사용
2. `/data/user/0/org.cortex.terminal`, `CORTEX_HOME`, `cortex-backup` 존재 시 → **`cortex`**
3. `WSL_DISTRO_NAME`, `WSL_INTEROP`, `/proc/version`의 Microsoft/WSL 문자열 존재 시 → **`wsl`**
4. 그 외 기본 리눅스 환경 → **`ubuntu`**

## 2. 플랫폼 Override 정책 5가지

`platforms/<platform>/profile.conf`에서 아래 5가지 지시어를 사용할 수 있습니다.

| 정책 | 구문 | 동작 |
| :--- | :--- | :--- |
| **Inherit** | `inherit \| <tool>` | 공통 스크립트와 설정을 그대로 사용 (미지정 시 기본값) |
| **Override** | `override \| <tool> \| <script_path> \| [check] \| [ver]` | 해당 플랫폼 전용 설치 스크립트·검증 명령으로 교체 |
| **Disable** | `disable \| <tool>` | 설치 실행 전에 해당 도구를 계획에서 완전히 제외 |
| **Append** | `append \| <tool> \| <script_path> \| <check> \| <ver>` | 해당 플랫폼에서만 설치할 도구를 기본 설치에 추가 |
| **Optional** | `optional \| <tool> \| <script_path> \| <check> \| <ver>` | 기본 설치에서는 제외하고 `--with <tool>` 또는 `--only <tool>`로 선택 설치 |

APT 기본 패키지 역시 `platforms/<platform>/packages.conf`에서 `+패키지명`(추가)과 `-패키지명`(제외)으로 사전 병합합니다.

## 3. 새로운 도구 추가 절차 (작업 단위)

프로그램을 하나 추가할 때마다 다음 순서를 하나의 Git 커밋 단위로 진행합니다.

1. `common/scripts/NN-<tool>.sh` 작성 (멱등성 보장, `lib/core.sh` 사용)
2. 필요 시 `common/dotfiles/<tool>/`에 설정 파일 추가 (`deploy_dotfile`로 백업 후 링크)
3. `common/packages/tools.conf`에 도구 등록
4. 플랫폼별 예외가 있으면 `platforms/<platform>/profile.conf`에 `override` / `disable` 반영
5. `bash install.sh --plan`으로 병합 결과 확인
6. `bash install.sh --only <tool>` 실행 및 `bash verify.sh` 검증
7. `docs/compatibility.md`에 테스트 결과 기록 후 Git 커밋 및 Push

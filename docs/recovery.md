# 백업 및 복원 가이드 (Recovery)

## 1. 역할 분리

| 저장소 / 도구 | 담당 영역 |
| :--- | :--- |
| **GitHub (`cli-setup`)** | 설치 스크립트, 설정 파일(Dotfiles), 호환성 문서 |
| **Cortex 내장 백업 (`cortex-backup`)** | 장애 시 기존 Cortex 환경 빠른 복원 |
| **개인 NAS / Android 공유 저장소** | 개인 작업 데이터, 히스토리, 암호화된 인증 백업, `cli-setup` 오프라인 사본 |

> GitHub 인증 정보 자체가 초기화될 수 있으므로, 인증 정보가 포함되지 않은 `cli-setup` 사본을 NAS나 공유 저장소에도 주기적으로 보관해 두는 것을 권장합니다.

## 2. Cortex 완전 재설치 절차

1. **기존 데이터 백업**: `cortex-backup` 및 개인 작업 데이터·인증 정보 별도 백업
2. **Cortex 삭제 및 신규 설치**: 새 Ubuntu 환경 초기화
3. **저장소 가져오기**: GitHub에서 `git clone https://github.com/ucarong/cli-setup.git` (또는 NAS 사본 복사)
4. **환경 재구성**:
   ```bash
   cd cli-setup
   bash install.sh --plan
   bash install.sh
   ```
5. **설치 검증**:
   ```bash
   bash verify.sh
   ```
6. **인증 및 개인 데이터 복원**: `gh auth login`, `agy` 로그인 및 필요한 개인 데이터만 선택 복원

## 3. 특정 도구에서 최신 버전 버그가 발생한 경우

- **이전 설정으로 복구**: Git 커밋 이력에서 정상 동작하던 시점의 설정 파일을 복원합니다.
  ```bash
  git log --oneline -n 10
  git checkout <정상-커밋-해시> -- <파일-경로>
  ```
- **특정 버전 고정 설치 (예: `gh`)**:
  ```bash
  GH_VERSION=2.65.0 bash install.sh --only gh --force
  ```
- **자동 백업본에서 기존 설정 되돌리기**:
  `cli-setup`이 설정을 덮어쓰기 전에 저장한 `~/.cli-setup-backups/<timestamp>/`에서 원래 파일을 복구할 수 있습니다.

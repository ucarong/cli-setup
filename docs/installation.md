# 설치 가이드 (Installation)

## 1. 사전 준비

신규 Ubuntu / WSL / Cortex 환경에서 최소 `git`과 `bash`가 필요합니다.

```bash
sudo apt update && sudo apt install -y git curl
```
*(Cortex 등 이미 `root`이거나 `sudo`가 없는 환경에서는 `sudo` 없이 실행합니다.)*

## 2. 저장소 클론

```bash
git clone https://github.com/ucarong/cli-setup.git
cd cli-setup
```

## 3. 설치 계획 미리보기 (`--plan`)

실제 설치를 실행하기 전에 현재 플랫폼 감지 결과와 병합된 도구 목록을 먼저 확인할 수 있습니다.

```bash
bash install.sh --plan
```

다른 플랫폼의 병합 결과를 시뮬레이션해 볼 수도 있습니다.

```bash
bash install.sh --platform cortex --plan
bash install.sh --platform ubuntu --plan
bash install.sh --platform wsl --plan
```

## 4. 설치 실행

```bash
# 전체 설치 + 자동 검증
bash install.sh

# 특정 도구만 설치 (선택 모듈 포함)
bash install.sh --only gh
bash install.sh --only wol

# 전체 기본 설치 + 선택(optional) 모듈 함께 설치
bash install.sh --with wol

# 업데이트 가능한 도구 확인 및 선별 업그레이드 (권장)
bash install.sh update
bash install.sh update --check        # 업데이트 가능 여부만 확인 (변경 없음)
bash install.sh update -y             # 확인 없이 바로 업그레이드
bash install.sh update flutter        # 특정 도구만 확인·업그레이드

# 이미 설치된 도구를 강제로 최신 안정 버전으로 재업그레이드
bash install.sh --upgrade
bash install.sh --only agy --upgrade

# 강제 재설치 (예: gh 특정 버전으로 롤백)
GH_VERSION=2.65.0 bash install.sh --only gh --force

# 민감정보·로컬 전용 설정 대화형 등록 (셸 히스토리/Git 미저장, mode 600)
bash install.sh --add list
bash install.sh --add opencode
bash install.sh --add zellij-ntfy
bash install.sh --add wol
```

## 5. 설치 후 초기 로그인 (기기별 1회)

인증 정보는 Git 저장소에 저장하지 않으므로, 각 기기에서 최초 1회 로그인합니다.

```bash
# 1) PATH 및 셸 설정 반영
source ~/.bashrc

# 2) GitHub CLI 로그인
gh auth login

# 3) Antigravity CLI 실행 및 로그인
agy

# 4) OpenAI Codex CLI 로그인 (SSH 환경에서는 --device-auth)
codex login

# 5) Claude Code CLI 실행 및 로그인
claude

# 6) Atuin 히스토리 동기화 (자체 서버는 ~/.config/atuin/config.toml의 sync_address 설정)
atuin login -u <사용자명> && atuin sync

# 7) (WSL) 민감정보·로컬 전용 설정 추가 (숨김 입력, 셸 히스토리/Git 미저장)
bash install.sh --add opencode        # OpenCode CLI 인증 (opencode auth login)
bash install.sh --add zellij-ntfy     # ntfy URL/토큰 및 Zellij Web URL 등록
bash install.sh --add wol             # 원격 PC Wake-on-LAN MAC/브로드캐스트 IP 등록
wol-wake ubuntu
```

## 6. 설치 검증 및 버전 스냅샷 생성

```bash
bash verify.sh

# Bash 및 Nushell 양쪽 셸 설정·환경변수·훅·PATH 동등성 검증
bash verify.sh --shells

# docs/compatibility.md에 기록할 Markdown 표 출력
bash verify.sh --markdown
```

설치 시 실제 설치된 버전 이력은 로컬 상태 파일 `~/.local/state/cli-setup/installed-versions.tsv`에도 자동 누적됩니다.

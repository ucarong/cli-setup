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

# 이미 설치된 도구를 최신 안정 버전으로 업그레이드
bash install.sh --upgrade
bash install.sh --only agy --upgrade

# 강제 재설치 (예: gh 특정 버전으로 롤백)
GH_VERSION=2.65.0 bash install.sh --only gh --force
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

# 5) Atuin 히스토리 동기화 (자체 서버는 ~/.config/atuin/config.toml의 sync_address 설정)
atuin login -u <사용자명> && atuin sync

# 6) (WSL) 원격 PC Wake-on-LAN 로컬 등록 및 실행 (MAC/IP는 Git 미포함, ~/.config/cli-setup/wol-hosts.conf 저장)
wol-wake --add ubuntu <MAC주소> <브로드캐스트IP>
wol-wake ubuntu
```

## 6. 설치 검증 및 버전 스냅샷 생성

```bash
bash verify.sh

# docs/compatibility.md에 기록할 Markdown 표 출력
bash verify.sh --markdown
```

설치 시 실제 설치된 버전 이력은 로컬 상태 파일 `~/.local/state/cli-setup/installed-versions.tsv`에도 자동 누적됩니다.

# 트러블슈팅 (Troubleshooting)

## 1. `agy` 설치 후 `command not found` 오류

`agy`는 `~/.local/bin/agy`에 설치됩니다. 현재 셸 세션에 `PATH`가 아직 반영되지 않았을 수 있습니다.

```bash
source ~/.bashrc
which agy
agy --version
```

## 2. `git push` 시 비밀번호 인증 실패

GitHub는 일반 비밀번호 대신 `gh auth login` 또는 Personal Access Token(PAT)을 요구합니다.

```bash
# 권장: gh가 설치되어 있다면
gh auth login
```

## 3. Cortex 환경에서 Antigravity CLI(`agy`) 내부 터미널 실행 오류

Android 보안 정책(SELinux / `libcortex-exec.so`)으로 인해 `agy` 에이전트가 직접 셸 명령을 실행할 때 `permission denied` 또는 `invalid argument`가 발생할 수 있습니다.

- **우회 방법**: 코드 및 스크립트 작성·수정은 `agy`에서 진행하고, `bash install.sh` / `git commit` / `git push` 같은 셸 명령은 Cortex 터미널에서 직접 실행합니다.

## 4. Cortex 1.30.1에서 Nushell 한글 입력 오류

- Cortex 앱 버전 업데이트(`1.30.3` 등) 후 재테스트하여 결과를 `docs/compatibility.md`에 기록합니다.

## 5. 특정 플랫폼에서 지원되지 않는 도구가 설치를 막을 때

`platforms/<platform>/profile.conf`에 아래 한 줄을 추가하면 설치 전 병합 단계에서 자동으로 제외됩니다.

```text
disable | <tool_id>
```

변경 후 `bash install.sh --plan`으로 제외 여부를 확인하세요.

## 6. Zellij 자동 시작을 잠시 끄고 일반 Bash로 진입하고 싶을 때

```bash
CLI_SETUP_NO_ZELLIJ=1 bash
# 또는
CORTEX_NO_ZELLIJ=1 bash
```

## 7. GitHub Releases 다운로드 중 API Rate Limit(403)이 발생할 때

비인증 GitHub API는 시간당 60회 제한이 있습니다. `gh auth login`으로 로그인해 두면 `lib/core.sh`가 자동으로 인증된 `gh api`(시간당 5,000회)를 사용합니다.

```bash
bash install.sh --only gh
gh auth login
bash install.sh
```

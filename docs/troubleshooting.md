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

## 3. Cortex 환경에서 Antigravity CLI(`agy`) 내부 터미널 실행 오류 및 `auto` 모드 미표시

- Android 15 커널 / Cortex 런타임은 Linux unprivileged user namespace(`unshare`) 시스템 콜을 지원하지 않습니다 (`unshare: Function not implemented`).
- 이 때문에 PC Ubuntu처럼 AppArmor 프로파일(`/etc/apparmor.d/agy`)로 샌드박스를 켤 수 없으며, `agy`의 샌드박스 기반 **`auto` 모드**가 `Shift+Tab` 목록에 표시되지 않습니다.
- **권장 워크플로**:
  - `agy`에서 `Shift+Tab`으로 `accept-edits` 모드를 사용하고, 필요 시 `/permissions`로 안전한 명령 규칙을 추가하거나,
  - 코드·스크립트 작성/수정은 `agy`에서 진행하고 `bash install.sh` / `git commit` / `git push` 같은 셸 명령은 Cortex 터미널에서 직접 실행합니다.

## 4. Cortex에서 정적 링크(`musl`) 바이너리의 가상 경로(`/home`, `/usr`) 오류 및 Nushell 플러그인

- Cortex는 `LD_PRELOAD`(`libcortex-hook.so`)로 `/home`, `/usr`, `/bin` 등 가상 Linux 경로를 변환합니다. 정적 링크(`musl`) 바이너리는 동적 링커를 쓰지 않아 `LD_PRELOAD`가 무시되므로 가상 경로 접근이 실패합니다.
- `cli-setup`은 `platforms/cortex/profile.conf`의 `override`로 `zoxide`, `yazi`, `nushell`을 동적 링크(`glibc`) 버전으로 자동 설치하고, `verify.sh`에서 `ldd`로 동적 링크 여부까지 검증합니다.
- **Nushell 플러그인(`plugin add`)**: Cortex의 `libcortex-hook.so`와 `nu-plugin`의 stdio IPC 핸드셰이크가 충돌하여 `plugin add`가 실패하고 백그라운드 프로세스가 남을 수 있으므로, `platforms/cortex/scripts/55-nushell.sh`에서는 자동 `plugin add`를 건너뜁니다. (`nu` 본체, 외부 명령 파이프, `zoxide`/`atuin` 연동은 정상 동작)
- **Nushell 한글 입력 오류**: Cortex 앱 버전 업데이트 후 재테스트하여 결과를 `docs/compatibility.md`에 기록합니다.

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

## 8. Android / Cortex에서 물리 `Esc` 키를 누르면 앱 창이 닫힐 때

Android 태블릿/키보드에서는 물리 `Esc` 키가 Android 뒤로가기(`KEYCODE_BACK`)로 전달되어 Cortex 창이 닫힐 수 있습니다.

- **해결 방법**: 터미널 표준 `ESC`(`0x1B`)와 완전히 동일한 **`Ctrl + [`** 를 사용하세요. Android 뒤로가기에 걸리지 않으며 Zellij, Helix(`hx`), Bash, Nushell 모두에서 정상적으로 `Esc`로 동작합니다.

## 9. Cortex Zellij 새 탭에서 Bash 프롬프트가 `~` 대신 `/home/...`로 표시될 때

Cortex에서 `/home`은 `$HOME`(`.../files/cortex/home`)의 bind mount인데, Zellij가 새 탭/패인을 열 때 `libcortex-hook.so`를 통해 가상 경로 `/home/...`를 초기 `PWD`로 전달합니다. Bash `\w`는 문자열이 `$HOME`과 일치할 때만 `~`로 축약하므로 `/home/...`로 그대로 표시됩니다.

- **해결 방법**: `platforms/cortex/dotfiles/bash/platform.bashrc`가 대화형 Bash 시작 시 `[[ /home -ef "$HOME" ]]`를 확인해 초기 `PWD`가 `/home` 또는 `/home/*`이면 `$HOME/...`로 자동 정규화합니다.

## 10. WSL 등에서 Zellij 자동 시작 시 `The session is not ready yet` 오류가 반복될 때

Windows Terminal의 이전 탭 자동 복원 등으로 두 개 이상의 셸이 수 밀리초 간격으로 동시에 열리면, 두 Zellij 클라이언트가 동시에 서버를 띄우다 한쪽 클라이언트가 `FirstClientConnected`를 보내지 못하고 종료되면서 초기화가 끝나지 않은 좀비 세션이 남을 수 있습니다. 이후 새 터미널의 `zellij-smart`가 해당 세션을 detached 세션으로 오인해 계속 attach를 시도하면서 오류가 반복됩니다.

- **해결 방법**: [zellij-smart](../common/dotfiles/zellij/zellij-smart)가 `flock`으로 동시 기동 경쟁을 직렬화하고, 클라이언트가 0개인 세션은 `action query-tab-names`로 정상 초기화 여부를 확인한 뒤 응답 없는 좀비 세션을 `zellij delete-session --force`로 자동 정리하고 새 세션으로 진입합니다.

## 11. Ubuntu 24.04/26.04 또는 WSL에서 SSH 커스텀 포트로 외부 접속이 안 될 때

1. **Ubuntu `ssh.socket` 포트 미동기화**: Ubuntu 24.04+/26.04+는 `ssh.socket` 소켓 활성화를 사용하므로 `/etc/ssh/sshd_config`의 `Port`만 바꾸고 `systemctl restart ssh`를 실행해도 여전히 22번 포트로 리스닝합니다.
   - `sudo systemctl daemon-reload && sudo systemctl restart ssh.socket` 실행 (또는 `bash install.sh --only ssh` 실행 시 자동 동기화) 후 `ss -tlnp`로 실제 포트 리스닝 여부를 확인하세요.
2. **WSL2 Mirrored 모드의 Windows Hyper-V 방화벽 차단**: 일반 Windows 방화벽 규칙이 아닌 **Hyper-V 방화벽 규칙**(`New-NetFirewallHyperVRule -VMCreatorId '{40E0AC32-46A5-438A-A0B2-2B479E8F2E90}'`)으로 해당 TCP 포트의 인바운드를 허용해야 LAN/외부에서 접속됩니다.
3. **외부 인터넷 접속 시**: 공유기에서 해당 포트를 Windows PC의 LAN IP로 포트포워딩하고, Windows 네트워크 프로필이 `개인(Private)`인지 확인하세요.

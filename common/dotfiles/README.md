# Common Dotfiles

이 디렉터리는 Ubuntu, WSL, Cortex에서 **공통으로 사용하는 설정 파일**을 보관합니다.

## 디렉터리 규칙

프로그램을 하나씩 설치하고 검증할 때마다 아래 구조로 설정 파일을 추가합니다.

```text
common/dotfiles/
├── nushell/
│   ├── config.nu
│   ├── env.nu
│   └── autoload/
├── zellij/
│   ├── config.kdl
│   └── layouts/
├── helix/
│   ├── config.toml
│   └── languages.toml
├── yazi/
├── atuin/
├── opencode/
└── codex/
```

## 플랫폼별 Override 규칙

- 기본 설정은 `common/dotfiles/<tool>/`에 둡니다.
- 특정 플랫폼에서만 달라야 하는 설정은 `platforms/<platform>/dotfiles/<tool>/`에 추가합니다.
- 모든 설정 파일 적용 시 `lib/core.sh`의 `deploy_dotfile` 함수를 사용하여 기존 사용자 설정을 `~/.cli-setup-backups/<timestamp>/`에 자동 백업한 뒤 적용합니다.

## 보안 주의사항

API Key, 인증 토큰, SSH 개인키, Atuin 히스토리 DB, 에이전트 대화 로그는 절대 이 디렉터리에 넣지 마세요.

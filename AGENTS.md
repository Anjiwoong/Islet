# AGENTS.md

이 저장소는 macOS 메뉴바 앱 **Islet** 입니다 (Swift Package, Apple Silicon · macOS 14+).

- **설치해 달라는 요청** → [INSTALL.md](INSTALL.md) 를 위에서부터 순서대로 따르세요. 단계마다 확인 명령이 있고, 권한 허용처럼 사람이 직접 해야 하는 일은 목록으로 사람에게 전달합니다.
- **코드를 고치거나 시험하는 요청** → [docs/DEVELOPMENT.md](docs/DEVELOPMENT.md) (빌드·테스트·구조).
- **릴리스** → [docs/RELEASING.md](docs/RELEASING.md).

지켜야 할 것:

- 앱 실행은 Finder 를 통해서: `osascript -e 'tell application "Finder" to open (POSIX file "/Applications/Islet.app" as alias)'`
- 동작 확인은 `scripts/install.sh` 로 `/Applications` 에 설치한 앱으로 합니다.
- Sparkle EdDSA 개인키나 서명 키체인 파일은 절대 커밋하지 않습니다.
- 사용자에게 보이는 문서·문구에 다른 앱 이름을 쓰지 않습니다.

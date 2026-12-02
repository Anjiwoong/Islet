# mediaremote-adapter (vendored)

- 원본: https://github.com/ungive/mediaremote-adapter
- 커밋: 9e9dcbe ("Also fix Python script line endings")
- 라이선스: BSD 3-Clause (`LICENSE`)
- 포함 범위: `bin/mediaremote-adapter.pl`, `include/`, `src/adapter`, `src/private`, `src/utility`, `src/test/NowPlayingTest.{h,m}` (어댑터가 import 함; 테스트 클라이언트 main·스크립트 제외), 수정 없음

macOS 15.4 부터 일반 앱은 비공개 MediaRemote 프레임워크로 "지금 재생 중" 정보를 읽을 수 없다.
이 어댑터는 MediaRemote 사용 권한이 있는 시스템 바이너리 `/usr/bin/perl`(com.apple.perl)이
도우미 프레임워크를 로드하게 해서 우회한다. Islet 은 `scripts/build-mediaremote-adapter.sh` 로
프레임워크를 빌드해 `Islet.app/Contents/Resources/MediaRemoteAdapter/` 에 넣고, perl 프로세스의 표준 출력(JSON)을 읽는다.

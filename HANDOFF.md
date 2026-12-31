# 이어서 작업할 AI와 개발자를 위한 안내

## 사용자가 원한 것

- 인디스쿨처럼 선생님들이 편하게 쓰되 더 따뜻하고 깔끔한 화면 (유치원·초등·중등·고등 전북 교사 전체 대상)
- 대표 일러스트 이미지는 넣지 않음
- 데스크톱 3단 라운지(`왼쪽 채널 아코디언 + 중앙 피드/게시판 + 오른쪽 나의 할 일/최근 글`) + 모바일 하단 5칸 탭 유지
- 주로 휴대폰으로도 확인하므로 모바일 스크롤·탐색이 쾌적해야 함
- **비로그인 상태에서는 글 목록·본문·첨부파일을 모두 비공개**
- **가입·교사 인증은 JB메신저에서 쓰는 전북교육청 웹메일(`@jbedu.kr`, `@jbe.go.kr`) 인증 + 비밀번호(10자 이상) 로그인으로 일원화**

## 바꾸지 말 것

- 6개 핵심 게시판(`talk`, `grade`, `work`, `qna`, `files`, `meet`)과 모바일 하단 메뉴 5칸
- 새 주제는 메뉴를 늘리지 말고 게시판 분류(`B`의 `cat` 또는 `levels`, `library`)로 추가
- 인디스쿨의 로고, 고유 메뉴 이름, 이미지는 가져오지 않기
- 모든 사용자 문자열은 `E()`로 XSS 이스케이프하고 링크는 `http(s)://`만 허용

## 파일 및 코드 구조

- `config.js`: `window.JBSCHOOL_CONFIG` (`supabaseUrl`, `supabaseAnonKey`, `allowedDomains`, `operatorEmail`). URL·키가 비어 있으면 로컬 `localStorage` 체험 모드로, 채워져 있으면 Supabase 실서비스 모드(`LIVE`)로 동작
- `index.html`: 화면·라우팅·Supabase DB/Auth/Storage 연동 일체
  - `isLocked()` / `gateView()`: 비로그인·미승인·비밀번호 초기 설정(`setPass`) 중에는 전체 화면을 잠그고 메뉴·검색·벨을 숨김. 만료 링크(`#error_code=otp_expired`) 한국어 안내, `#access_token` 주소창 자동 정리, 메일 재발송 60초 쿨다운, 선택형 아이디 저장 포함
  - `posts_feed` / `comments_feed` 연동: 공지 분리 로드 + 분류별·정렬별 서버 페이지네이션(`ensurePage`, `PAGE_SIZE = 60`) + 통합·파일명·태그·출처 서버 검색(`ilike`) + 상세 화면(`#/p/<id>`) 전체 댓글 개별 조회 적용
  - 모바일 UX (`<900px`): 하단 탭(`우리 학교급`, `업무가방`, `메뉴`) 클릭 시 고정 바텀시트 서랍(`.channels.expanded` + `#sheetBg` + 3열 칩 그리드) 토글, 모바일 상단 접이식 `나의 할 일`(`#mTodo`) 제공
  - 게시판 심화 기능: 즐겨찾기(`★`), 기기별 초안 자동저장(`draftBar`), Q&A 답변 채택(`해결 완료`), 자료실 대상 학년·파일 형식 필터, 본문 굵게(`**`)·형광펜(`==`) 서식
  - 첨부파일 및 프로필 아이콘(`attachments` 버킷): 글당 최대 5개·파일당 15MB, 프로필 아이콘 50KB 이하 WebP 자동 압축(`profiles.has_icon` 및 `posts_feed.author_icon`으로 불필요한 원본 테이블/Storage 조회 없이 렌더링)
  - 별명 및 익명 제보 정책: 신규 글·댓글은 고유 별명(기본값 `전북쌤` 불가, 설정 후 30일 고정, 관리자 예외 허용)으로 작성하며 기존 익명 글·댓글은 익명 유지. 민감한 제보는 외부 Google 설문 `익명 제보함`으로 분리
- `supabase/schema.sql` & `supabase/named-only.sql`: 전체 PostgreSQL/Storage 스키마 + `app_private` 보안 함수·트리거(`PUBLIC/anon/authenticated` 내부 함수 실행 권한 회수 완료)
- `check-boards.cjs`: 게시판 분류·별명 규칙·초안·필터·Q&A 해결 회귀 검증 스크립트

## 색

배경 `#fffafa` (라운지 `#f6f6f7`), 글자 `#43343a`, 강조 `#bf4762`, 진한 강조 `#a63a53`, 연분홍 `#fdebee`, 세이지 `#e6f0e8`, 살구 `#ffeedd`, 라일락 `#efeaf8`, 하늘 `#e5f1f7`

**주의:** 관리자용 비밀 키(`secret` / `service_role`)와 SMTP 비밀번호는 절대 프론트엔드 파일(`config.js`, `index.html`)이나 GitHub 저장소에 올리지 말 것.

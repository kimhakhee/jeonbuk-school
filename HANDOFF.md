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
- 새 주제는 메뉴를 늘리지 말고 게시판 분류(`B`의 `cat` 또는 `levels`)로 추가
- 인디스쿨의 로고, 고유 메뉴 이름, 이미지는 가져오지 않기
- 모든 사용자 문자열은 `E()`로 XSS 이스케이프하고 링크는 `http(s)://`만 허용

## 파일 및 코드 구조

- `config.js`: `window.JBSCHOOL_CONFIG` (`supabaseUrl`, `supabaseAnonKey`, `allowedDomains`, `operatorEmail`). URL·키가 비어 있으면 로컬 `localStorage` 체험 모드로, 채워져 있으면 Supabase 실서비스 모드(`LIVE`)로 동작
- `index.html`: 화면·라우팅·Supabase DB/Auth/Storage 연동 일체
  - `isLocked()` / `gateView()`: 비로그인·미승인·비밀번호 초기 설정(`setPass`) 중에는 전체 화면을 잠그고 메뉴·검색·벨을 숨김. 만료 링크(`#error_code=otp_expired`) 한국어 안내, `#access_token` 주소창 자동 정리, 메일 재발송 60초 쿨다운 포함
  - `posts_feed` / `comments_feed` 연동: 전체 테이블 일괄 로드(기존 게시글 300개·댓글 1,000개 잘림 한계)를 제거하고 공지 분리 로드 + 페이지네이션(`PAGE_SIZE = 60` + 서버 `더 보기`) + 게시판별·검색어별·스크랩별 서버 보강 조회 + 상세 화면(`#/p/<id>`) 진입 시 해당 게시글 전체 댓글 개별 조회 적용
  - 모바일 UX (`<900px`): 하단 탭(`우리 학교급`, `업무가방`, `메뉴`) 클릭 시 본문 스크롤을 깨뜨리지 않는 고정 바텀시트 서랍(`.channels.expanded` + `#sheetBg` + 3열 칩 그리드) 토글, 모바일 상단 접이식 `나의 할 일`(`#mTodo`) 제공
  - 첨부파일(`attachments` 버킷): 글당 최대 5개·파일당 15MB(`hwp·hwpx·pdf·오피스·이미지·zip·txt`), 서명 URL(`createSignedUrls` / 원본 한글 파일명 `download`)로 미리보기·다운로드
  - 익명(`is_anon`), 1단계 대댓글(`parent_id`), 상단 알림 벨(`notifications`), 관리자 화면(`#/admin`: 대기·차단 회원 이메일 조회, 신고 해결·카운트 초기화, 숨김 게시글·댓글 관리)
- `supabase/schema.sql`: PostgreSQL 스키마 + `app_private` 보안 함수·트리거 + `security_invoker = true` 뷰(`posts_feed`, `comments_feed`, `admin_pending_users`) + `notifications` + `storage.buckets` / `storage.objects` RLS

## 색

배경 `#fffafa` (라운지 `#f6f6f7`), 글자 `#43343a`, 강조 `#bf4762`, 진한 강조 `#a63a53`, 연분홍 `#fdebee`, 세이지 `#e6f0e8`, 살구 `#ffeedd`, 라일락 `#efeaf8`, 하늘 `#e5f1f7`

## 단계별 진행 현황

- **1단계 (완료):** 정적 화면 결함 수정 및 XSS·표준 링크 정비
- **2단계 (완료):** Supabase DB·RLS 전 테이블 잠금, 전북교육청 웹메일 인증 + 비밀번호 로그인, 데스크톱 3단 라운지 및 유·초·중·고 학교급 확장
- **3단계 (완료):** 페이지네이션·개별 댓글 조회(1,000개 잘림 해소), 모바일 바텀시트·상단 할 일 바, 15MB 비공개 파일·사진 첨부(Storage), 익명 작성 마스킹 뷰, 1단계 대댓글, 실시간 알림 벨, 관리자 신고 해결·댓글 관리, 운영 초기 공지글 시드
- **남은 외부 설정 (운영자 직접 진행):** 대량 가입 오픈 전 Supabase Dashboard → `Authentication` → `Emails (SMTP Settings)`에서 Custom SMTP(Resend 등) 연결 및 `URL Configuration`에 GitHub Pages 주소 확인

**주의:** 관리자용 비밀 키(`secret` / `service_role`)와 SMTP 비밀번호는 절대 프론트엔드 파일(`config.js`, `index.html`)이나 GitHub 저장소에 올리지 말 것.

# 이어서 작업할 AI와 개발자를 위한 안내

## 사용자가 원한 것

- 인디스쿨의 구조를 참고하되 더 따뜻하고 깔끔한 화면. 여성이 많은 교직 특성을 고려한 디자인
- 대표 이미지는 넣지 않음 (한옥 그림을 넣었다가 사용자 요청으로 뺌)
- 현재 구성을 마음에 들어 함. 메뉴가 늘어 복잡해지는 것을 걱정함
- 주로 휴대폰으로 확인함
- **비로그인 상태에서는 글 목록과 본문을 모두 비공개**
- **가입·교사 인증은 JB메신저에서 쓰는 전북교육청 웹메일(`@jbedu.kr`, `@jbe.go.kr`) 인증으로 일원화**

## 바꾸지 말 것

- 첫 화면 바로가기 6개, 하단 메뉴 5칸
- 새 주제는 메뉴를 늘리지 말고 게시판 분류(`B`의 `cat`)로 추가
- 인디스쿨의 로고, 고유 메뉴 이름, 이미지는 가져오지 않기

## 파일 및 코드 구조

- `config.js`: `window.JBSCHOOL_CONFIG` (`supabaseUrl`, `supabaseAnonKey`, `allowedDomains`, `operatorEmail`). URL·키가 비어 있으면 로컬 `localStorage` 체험 모드로, 채워져 있으면 Supabase 실서비스 모드로 자동 전환
- `index.html`: 화면·라우팅·Supabase 연동 일체
  - `LIVE`: Supabase 연결 여부
  - `isLocked()`: 비로그인·미승인 시 전체 화면을 `gateView()`로 잠그고 상단·하단 메뉴를 숨김
  - `gateView()`: 전북교육청 웹메일(`@jbedu.kr`, `@jbe.go.kr`) 매직링크 + 6자리 OTP 인증번호 겸용 로그인 화면
  - `loadRemote()`: 승인된 교사(`status === 'approved'`)일 때만 `posts`, `comments`, `post_likes`, `post_scraps`, `user_private.todos` 로드
  - `reportDlg()`, `adminView()`, `legalDlg()`: 신고(3회 누적 자동 숨김), 관리자 화면(`#/admin`), 이용약관·개인정보 처리방침 모달
  - `E()` / `L()`: 모든 사용자 입력 XSS 이스케이프 및 `http(s)://` 안전 외부 링크 변환
- `supabase/schema.sql`: PostgreSQL 스키마 + 비노출 `app_private` 보안 함수 + 전 테이블 RLS + FK 인덱스 + 권한 위변조 차단 트리거

## 색

배경 `#fffafa`, 글자 `#43343a`, 강조 `#bf4762`, 연분홍 `#fdebee`, 세이지 `#e6f0e8`, 살구 `#ffeedd`, 라일락 `#efeaf8`, 하늘 `#e5f1f7`

## 단계별 진행 현황

- **1단계 (완료):** 정적 화면 결함 6가지 수정 (`#wf` DOM clobbering 버그, `도란도란` 글 수정, 내 댓글 수정·삭제, 자료실·본문 URL 링크, `href` 표준 링크 복원, 예시 글 숨김 토글)
- **2단계 (완료):** Supabase DB·RLS 전 테이블 잠금, 전북교육청 웹메일 로그인·자동 승인, 비로그인 전체 비공개 게이트, 신고·3회 자동 숨김, 관리자 화면(`#/admin`), 이용약관·개인정보 처리방침
- **3단계 (예정):** 자료실 실제 파일 업로드(Supabase Storage 버킷 + 확장자·용량 제한 RLS) 및 Custom SMTP(Resend 등) 연결

**주의:** `service_role` 비밀 키와 SMTP 비밀번호는 절대 프론트엔드 파일(`config.js`, `index.html`)이나 GitHub 저장소에 올리지 말 것.

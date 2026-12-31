# 전북스쿨

전북 유치원·초등·중등·고등 교사를 위한 비공개 커뮤니티 사이트입니다.
정적 파일(`index.html`, `config.js`)만으로 GitHub Pages에 배포하며, 백엔드·인증·첨부파일·비공개 권한 제어(RLS)는 **Supabase**를 사용합니다.

## 메뉴 및 게시판 구조 (`HANDOFF.md` 원칙 준수)

- 6개 게시판:
  - `도란도란` (`일상`, `고민`, `칭찬`, `정보`)
  - `우리 학교급` (`유치원` 연령·학급별, `초등학교` 학년·전담·특수별, `중학교`·`고등학교` 17개 교과·특수별)
  - `업무가방` (`교무`, `연구`, `생활`, `정보`, `에듀파인·예산`, `방과후·돌봄`, `행사`)
  - `묻고 답하기` (`학급운영`, `학부모 상담`, `수업`, `나이스`, `복무·인사`)
  - `자료실` (`유치원`, `초등교과`, `중등교과`, `전담·특수`, `학급경영`, `업무·서식`, `연수·정보`)
  - `지역 모임` (전북 14개 시군)
- 모바일 하단 메뉴 5칸: `홈`, `우리 학교급`(바텀시트), `글쓰기`, `업무가방`(바텀시트), `메뉴`(바텀시트)
- 주요 기능:
  - **사진·문서 직접 첨부:** 게시글당 최대 5개, 파일당 15MB 이하 (`jpg·png·webp·gif`, `hwp·hwpx`, `pdf`, `doc·docx·xls·xlsx·ppt·pptx`, `zip`, `txt`) 비공개 Storage 업로드·미리보기·원본 파일명 다운로드
  - **익명 작성:** 글·댓글·답글 작성 시 별명과 근무 지역을 숨기고 `익명쌤(비공개)`으로 표시 (소규모 시군 교사 신원 보호)
  - **1단계 대댓글 및 알림 벨:** 댓글에 대한 답글(`parent_id`) 작성 및 상단 알림 벨 배지·바로가기
  - **편의·운영 도구:** 스크랩 보관함, 나의 할 일(모바일 상단 접이식 바 포함), 신고 3회 누적 자동 숨김, 관리자 화면(`#/admin`: 대기·제한 회원 이메일 확인, 신고 해결·초기화, 숨김 글·댓글 관리)

## 핵심 보안 및 교사 인증 방식

1. **비로그인 전체 비공개:** 로그인 및 교사 승인 전에는 게시글 목록·제목·본문·댓글·첨부파일이 화면과 DB/Storage(RLS) 양쪽에서 모두 차단됩니다.
2. **전북교육청 웹메일 인증 + 비밀번호 로그인:** JB메신저에서 사용하는 `@jbedu.kr`, `@jbe.go.kr` 이메일로 인증 링크를 받아 비밀번호(10자 이상)를 설정한 뒤 간편하게 로그인합니다. (급여명세서·재직증명서 파일을 수집하지 않음)
3. **이메일·작성자 UUID 비공개 분리:** 회원의 이메일과 개인 할 일은 `user_private` 테이블에 분리되고, 피드·댓글 조회는 `security_invoker = true` 뷰(`posts_feed`, `comments_feed`)를 통해 작성자 `author_id`를 노출하지 않습니다.
4. **신고 및 보호:** 3명 이상 신고가 누적된 글·댓글은 즉시 자동 숨김 처리되며 관리자가 검토 후 해결(초기화)·복구·삭제할 수 있습니다.

## 운영 설정 순서

1. **DB·Storage 스키마:** `supabase/schema.sql` 적용 완료 (서울 리전 프로젝트 `snaiixfkwvjhjmesbwvi`)
2. **프론트엔드 연결:** `config.js`에 `supabaseUrl`과 공개용 키(`sb_publishable_...`) 연결 완료 (**주의: 관리자 비밀 키는 절대 입력 금지**)
3. **접속 주소(Site URL) 확인:** Supabase Dashboard → `Authentication` → `URL Configuration`의 `Site URL`과 `Redirect URLs`에 `https://kimhakhee.github.io/jeonbuk-school/`가 등록되어 있는지 확인합니다.
4. **이메일 발송(Custom SMTP) 연결 (다수 교사 가입 오픈 전 필수):** Supabase 기본 메일은 시간당 발송 건수 제한이 있으므로, Supabase Dashboard → `Authentication` → `Emails (SMTP Settings)`에서 Resend·Brevo·Gmail 앱 비밀번호 등 Custom SMTP를 연결합니다.
5. **유출 비밀번호 차단(권장):** Supabase 플랜에서 지원하는 경우 `Authentication` → `Attack Protection / Password Security`에서 `Leaked Password Protection`을 활성화합니다.

## GitHub Pages로 배포하기

1. 저장소 루트에 `index.html`, `config.js`, `README.md`, `HANDOFF.md`, `supabase/schema.sql`을 반영합니다.
2. GitHub 저장소 `Settings > Pages`에서 `main` 브랜치 `/ (root)` 배포를 유지합니다.

# 전북스쿨

전북 교사를 위한 비공개 커뮤니티 사이트입니다.
정적 파일(`index.html`, `config.js`)만으로 GitHub Pages에 배포하며, 백엔드·인증·비공개 권한 제어(RLS)는 **Supabase**를 사용합니다.

## 메뉴 구조 (`HANDOFF.md` 고정 원칙)

- 첫 화면 바로가기 6개: `도란도란`, `우리 학교급`, `업무가방`, `묻고 답하기`, `자료실`, `지역 모임`(전북 14개 시군)
- 모바일 하단 메뉴 5칸: `홈`, `우리 학교급`, `글쓰기`, `업무가방`, `전체`
- 부가 기능: 스크랩 보관함, 나의 할 일, 내 프로필, 신고·자동 숨김, 관리자 관리(`#/admin`), 이용약관·개인정보 처리방침

## 핵심 보안 및 교사 인증 방식

1. **비로그인 전체 비공개:** 로그인 및 교사 승인 전에는 게시글 목록·제목·본문·댓글이 화면과 DB(RLS) 양쪽에서 모두 차단됩니다.
2. **전북교육청 웹메일 인증:** JB메신저에서 사용하는 `@jbedu.kr`, `@jbe.go.kr` 이메일로 인증 링크 또는 6자리 인증번호를 받아 가입·로그인합니다. (급여명세서·재직증명서 파일을 수집하지 않음)
3. **이메일 비공개 분리:** 회원의 이메일과 개인 할 일은 `user_private` 테이블에 분리되어 다른 회원에게 노출되지 않으며, 화면에는 별명과 시군만 표시됩니다.
4. **신고 및 보호:** 3명 이상 신고가 누적된 글·댓글은 즉시 자동 숨김 처리됩니다.

## 운영 설정 순서

1. **DB 스키마:** `supabase/schema.sql` 적용 (전 테이블 RLS 활성화)
2. **프론트엔드 연결:** `config.js`에 `supabaseUrl`과 공개용 키(`sb_publishable_...` 또는 `anon` 키) 입력 (**주의: `service_role` 비밀 키는 절대 입력 금지**)
3. **이메일 발송(Custom SMTP) 연결:** 다른 선생님들의 `@jbedu.kr` 메일로 인증번호를 보내려면 Supabase Dashboard → `Authentication` → `Emails (SMTP Settings)`에서 무료 SMTP(예: Gmail 앱 비밀번호, Resend, Brevo)를 연결합니다.
4. **접속 주소(Site URL) 등록:** GitHub Pages 배포 후 Supabase Dashboard → `Authentication` → `URL Configuration`의 `Site URL`과 `Redirect URLs`에 배포 주소(`https://<계정>.github.io/<저장소>/`)를 등록합니다.
5. **최초 운영자 관리자 지정:** 본인 웹메일로 첫 로그인 후 Supabase SQL Editor에서 아래 SQL을 한 번 실행합니다.
   ```sql
   update public.profiles
   set role = 'admin', status = 'approved'
   where id = (select id from public.user_private where email = '본인아이디@jbedu.kr');
   ```

## GitHub Pages로 공개하기

1. 저장소 루트에 `index.html`, `config.js`, `README.md`를 올립니다.
2. GitHub 저장소 `Settings > Pages`에서 Source를 `Deploy from a branch`(`main` / `/ (root)`)로 설정합니다.

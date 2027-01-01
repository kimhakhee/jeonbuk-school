# 이어서 작업할 AI와 개발자를 위한 안내

## 사용자가 원한 것

- 인디스쿨처럼 편하되 **기능·버튼 과잉 없이 직관적이고 따뜻한 화면** (유치원·초등·중등·고등 전북 교사 전체 대상)
- 비공개 커뮤니티 화면에는 대표 일러스트를 넣지 않음. 공개 메인에는 14개 시군 지도와 지역별 일러스트를 유지함.
- **뺄셈 원칙 적용**: 120개로 쪼개져 빈 방을 만들던 세부 방을 없애고 핵심 큰 방(`유치원·초등·중등·고등`)과 말머리 칩으로 통합, 중복 검색창·서식 툴바·수동 초안 버튼 제거
- **`나의 할 일` 필수 유지**: 사이트를 보다가 원래 하려던 학교 업무를 잊지 않도록 PC 우측 상단 + 모바일 상단 **‘다음 할 일 1줄 즉시 노출 바’** 유지
- **공개 소개 페이지를 제외한 커뮤니티 비로그인 비공개** 및 **전북교육청 웹메일(`@jbedu.kr`) 인증 + 비밀번호(10자 이상) 로그인**

## 바꾸지 말 것

- 5개 핵심 게시판(`talk`, `grade`, `qna`, `files`, `meet`)과 모바일 하단 메뉴 5칸(`홈`, `지역 모임`, `글쓰기`, `학교급`, `메뉴`)
- 게시판 세부 방 개수 늘리지 말기:
  - `학교급`(`grade`): `유치원 · 초등 · 중등 · 고등` 4개 방 고정 (전담·비교과·특수는 각 학교급 방 안의 세부 말머리)
  - `자료실`(`files`): `유치원 · 초등 · 중등 · 고등` 4개 방 고정
  - `묻고 답하기`(`qna`), `지역 모임`(`meet`): 하위 방 없이 단일 통합 목록 + 상단 말머리 칩
  - `업무가방`(`work`) 게시판은 중복이라 제거함(2027-01-01) — 되살리지 말 것. `posts_feed`에 남아 있는 `board='work'` 글은 `boardKey()`가 자료실(`files`) 글로 옮겨 보여 주고(`ensurePage`는 자료실에서 `board in ('files','work')`를 읽음), 옛 주소 `#/b/work`는 `#/b/files`로 리다이렉트(`redirectRetired`)한다. `supabase/schema.sql`의 `board` check 제약은 기존 글 보존을 위해 일부러 그대로 둠
- 모든 사용자 문자열은 `E()`로 XSS 이스케이프하고 링크는 `http(s)://`만 허용
- **유튜브 링크는 썸네일 미리보기(라이트 임베드)로 보여 주되, 허용한 YouTube 도메인과 정확한 11자리 영상 ID만 임베드**할 것 (`ytId()`). DB 변경 없이 `index.html` 안에서만 처리한다

## 파일 및 코드 구조

- 공식 주소: `https://jeonbukschool.com/` (`CNAME`, GitHub Pages). 기존 GitHub Pages 주소는 자동 이동.
- `welcome.html`: 비로그인 공개 웰컴(14개 시군 지도·소개·이용 안내·교육청/교육신문 바로가기). 인증 링크는 `index.html` 루트 쿼리로 연결하며, 새 주소의 루트에서 가입·재전송·비밀번호 찾기 인증을 반환받음. 공개 웰컴 `noindex,nofollow` 유지.
- `brand.css`, `brand-wordmark.svg`: 공개·인증·커뮤니티 공통 폰트 및 워드마크.
- `config.js`: `window.JBSCHOOL_CONFIG` (`supabaseUrl`, `supabaseAnonKey`, `allowedDomains`, `operatorEmail`)
- `index.html`:
  - `normSchool()` / `normFiles()` / `roomServerClause()`: 기존 세분화 카테고리(`초등학교 · 3학년`, `국어`, `업무·서식` 등)로 저장된 데이터도 손실 없이 새 4방/5방 및 말머리로 100% 하위 호환 매핑
  - 단일 상단 통합검색(`#sf`): 제목·본문·분류·작성자·첨부파일명 서버 `ilike` 통합 검색 + 게시판별 결과 필터 칩
  - 미니멀 글쓰기(`write`): 분류·제목·내용·파일첨부만 기본 노출, 작성 중 초안은 자동 저장 및 창 재진입 시 자동 복원(`autoRestoreDraft`), 링크·출처는 `<details id="moreFields">`로 접힘
  - 간결한 프로필(`profile`): 프로필 사진(50KB WebP) + `별명`(30일 고정, `전북쌤` 불가) + `내 학교급`(`profiles.school_level`) + `근무 시군` → 우측 최신 글 요약란 자동 연결
  - 유튜브 미리보기(라이트 임베드): 참고 링크(`link_url`)와 본문에서 YouTube URL을 찾아(`ytId()`·`ytIdsFrom()`·`ytList()`) 중복을 빼고 보여 준다. 홈 피드·검색 카드와 게시판 목록(`rowp`)은 첫 영상 1개, 게시글 상세(`detail`, `post(p,1)`)는 최대 3개. 처음에는 `i.ytimg.com/vi/{id}/hqdefault.jpg` 썸네일 + 재생 버튼(`.yt-lite`)만 두고, 클릭하면(`document` click 핸들러의 `.yt-lite` 분기) 그 자리를 `https://www.youtube-nocookie.com/embed/{id}?autoplay=1&rel=0` iframe으로 바꿔 바로 재생한다. 참고 링크가 YouTube면 원문 링크 바(`att`)를 따로 중복 표시하지 않고 카드 오른쪽 위 `↗`(YouTube에서 보기)로 연다. 게시판 목록 행은 `.bl-row`로 감싸 `<a>` 안에 `<button>`이 중첩되지 않게 했다. `<head>`의 CSP 메타 태그(`default-src 'self'` 기준)가 `i.ytimg.com` 썸네일·`youtube-nocookie.com` iframe·Supabase·jsDelivr만 허용하므로, 새 외부 출처를 쓰면 CSP에도 추가해야 한다
- `supabase/schema.sql`: 전체 PostgreSQL/Storage 스키마 (`profiles.school_level`, `profiles.has_icon`, `app_private` 트리거·권한 회수, `posts_feed`·`comments_feed` 뷰 포함)
- `check-boards.cjs`: 방 통합·하위 호환 매핑·별명 규칙·할 일 1줄 노출·자동 초안·Q&A 해결 회귀 검증 스크립트
- `check-youtube.cjs`: 유튜브 URL 허용 도메인·11자리 ID 엄격 검증, 악성 URL 거부, 추출·중복 제거·개수 한도, 렌더 위치, 클릭 시 iframe 교체·이벤트 차단 검증 스크립트

## 색 (단일 톤 통일)

배경 `#fbf8f5`, 카드 `#ffffff`, 보조면 `#f4efea`, 본문 `#33262b`, 보조글자 `#6c5860`, 선 `#ebded8`, 강조 `#c24a54`, 진한 강조 `#ad3f4b`, 소프트 강조 `#fdf0ee`

**주의:** 관리자용 비밀 키(`secret` / `service_role`)와 SMTP 비밀번호는 절대 프론트엔드 파일이나 GitHub 저장소에 올리지 말 것.

## 글쓰기와 분류

새 글과 수정은 가운데 열에 표시한다. 도란도란에는 분류가 없고, 중등과 고등에는 학년 선택이 없다. 기존 행정 자료는 자료실 전체와 검색에서 열람한다. 기존 업무가방(`work`) 글도 자료실 전체와 검색에서 열람한다. 상단 고정 및 공통 공지는 관리자 전용이다.

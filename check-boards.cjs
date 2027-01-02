const fs=require('fs'),assert=require('assert/strict');

// A schema edit must preserve SQL dollar quoting and must never duplicate the installation script.
const schema=fs.readFileSync('supabase/schema.sql','utf8');
const count=(text,needle)=>text.split(needle).length-1;
assert.equal(count(schema,'create table if not exists public.profiles ('),1);
assert.equal(count(schema,'create or replace function app_private.guard_jb_webmail()'),1);
assert.equal(count(schema,'create trigger trg_guard_jb_webmail'),1);
assert.equal(count(schema,'\x24\x24')%2,0);
assert(schema.includes("as \x24\x24\nbegin\n  if coalesce(new.email,'') !~* '^[^@[:space:]]+@jbedu[.]kr\x24' then"));
assert(!schema.includes('jbe.go.kr'));

// Public landing page: all region fill/label pairs and colored headings must meet 4.5:1.
const welcomeHTML=fs.readFileSync('welcome.html','utf8'),indexHTML=fs.readFileSync('index.html','utf8');
const regionData=JSON.parse(welcomeHTML.split('\n').find(l=>l.startsWith('const DATA = ')).slice('const DATA = '.length));
const helpers=welcomeHTML.slice(welcomeHTML.indexOf('function colorLuminance('),welcomeHTML.indexOf('function choose('));
const a11y=new Function(helpers+'return {regionTextColors,colorContrast}')();
assert.equal(regionData.length,14);
for(const region of regionData){const color=region[2],t=a11y.regionTextColors(color);assert(a11y.colorContrast(color,t.label)>=4.5,region[0]+' selected label');assert(a11y.colorContrast('#fbf8f5',t.heading)>=4.5,region[0]+' heading')}
assert(a11y.colorContrast('#fbf8f5','#776d65')>=4.5);
assert(welcomeHTML.includes('fill:var(--pick-label)')&&welcomeHTML.includes('color:var(--pick-label)'));
assert(!welcomeHTML.includes('rel="noopener"'));
for(const html of [welcomeHTML,indexHTML]){assert(html.includes('property="og:image"'));assert(html.includes('<noscript>'))}
assert(/supabase-js@2\.91\.0\/dist\/umd\/supabase\.js" integrity="sha384-[A-Za-z0-9+/]{64}" crossorigin="anonymous"/.test(indexHTML));
assert(welcomeHTML.includes('noindex,nofollow'));
for(const html of [welcomeHTML,indexHTML]){assert(html.includes('전북 교사 광장입니다.')&&!html.includes('전라북도 교사 광장'));assert(html.includes('교육청 공식 사이트가 아닌 교사들의 자발적 커뮤니티입니다.'));assert(html.includes('mailto:kimhh0904@gmail.com'));assert(html.includes('개인정보 처리방침')&&html.includes('이용약관'))}
assert(!indexHTML.includes('전북 교직원 전용'));assert(indexHTML.includes('4주 보관 후 만료 백업을 삭제'));assert(indexHTML.includes('계정과 작성한 글·댓글·첨부파일'));assert(indexHTML.includes('정보주체의 권리와 문의'));assert(indexHTML.includes('name="teacher_confirm" required'));assert(indexHTML.includes('교사 신분을 별도로 증명하지'));
// Deep-link paths are logical routes, not browser anchor targets; they keep the header visible.
assert(welcomeHTML.includes('id="about-content"')&&welcomeHTML.includes('id="guide-content"'));
assert(!/id="(?:about|guide)"/.test(welcomeHTML));
assert.equal(regionData.flatMap(r=>r[3]).length,56);
for(const region of regionData)for(const feature of region[3])assert(feature[1].split('\n').length<=2);
assert(welcomeHTML.includes('https://www.sunchang.go.kr/tour')&&!welcomeHTML.includes('old.sunchang.go.kr'));
assert(welcomeHTML.includes('https://k-knowledge.kr/srch/read.jsp?id=292765282')&&!welcomeHTML.includes('filedown.php'));
for(const html of [welcomeHTML,indexHTML])assert(!/fonts\.googleapis\.com|fonts\.gstatic\.com|Gowun Dodum/.test(html));
assert(indexHTML.includes("tab('#/b/meet','meet','지역 모임'"));
for(const bg of ['#fbf8f5','#ffffff','#f4efea'])assert(a11y.colorContrast(bg,'#ad3f4b')>=3,'focus outline');
const js=fs.readFileSync('index.html','utf8').split('<script>').pop().split('</script>')[0];
const m=new Map(),localStorage={getItem:k=>m.get(k)??null,setItem:(k,v)=>m.set(k,String(v)),removeItem:k=>m.delete(k)};
const history={replaceState(s){this.state=s},pushState(s){this.state=s}},self={},top=self;let scrollY=325;const scrollTo=(x,y)=>{scrollY=y};
const window={},location={hash:'#/b/files/초등'},addEventListener=()=>{},document={addEventListener,querySelector:()=>({elements:{},dataset:{},addEventListener,showModal(){}})};
eval(js.slice(0,js.indexOf("addEventListener('popstate'"))+`
assert(validNick('우리쌤'));assert(!validNick('전북쌤'));assert(!validNick('IlIl01'));assert(!validNick('가가가가'));assert(!validNick('학교학교학교'));
assert.deepEqual(CFG.allowedDomains,['jbedu.kr']);assert(allowedEmail('example@jbedu.kr'));assert(allowedEmail('EXAMPLE@JBEDU.KR'));assert(!allowedEmail('example@example.com'));assert(!allowedEmail('example@jbedu.kr.example.com'));
assert(!loginCard().includes('name="remember" checked'));
rememberEmail('example@jbedu.kr');initRemember();assert(loginCard().includes('example@jbedu.kr'));assert(authState.remember);
rememberEmail('');initRemember();assert(!loginCard().includes('example@jbedu.kr'));assert(!authState.remember);
assert(!home().includes('name="anon"'));assert(channelNav('talk').includes('익명 제보함'));
assert(mTodoBar().includes('생활기록부 한 번 더 살펴보기'));
assert.deepEqual(B.grade.rooms,['유치원','초등','중등','고등']);
assert.deepEqual(B.files.rooms,['유치원','초등','중등','고등']);
assert.deepEqual(REG,['고창','군산','김제','남원','무주','부안','순창','완주','익산','임실','장수','전주','정읍','진안']);
assert(!post(S.posts.find(x=>x.b==='talk'&&!x.no),false,true).includes('>도란도란</span>'));
assert(post(S.posts.find(x=>x.b==='talk'&&!x.no)).includes('>도란도란</span>'));
cur='#/b/files/유치원';filt=roomChoice();const emptyBoard=board('files');assert(emptyBoard.includes('모든 학교급')&&emptyBoard.includes('전체 말머리')&&emptyBoard.includes('아직 등록된 자료가 없어요.'));assert(emptyBoard.includes('data-row'));
cur='#/b/meet';filt='전체';const meeting=board('meet');assert(meeting.indexOf('내 지역(전주)')<meeting.indexOf('data-filt="고창"'));assert(meeting.indexOf('data-filt="고창"')<meeting.indexOf('data-filt="군산"'));assert(meeting.includes('chip-next'));
cur='#/search/수업';searchBoard='';const search=searchView('수업');assert(search.includes('bl search-list')&&search.includes('학교급 · 고등 · 예체능·진로'));
cur='#/';filt='전체';subFilt='';mode='join';assert(loginCard().includes('인증 메일 받기'));mode='reset';assert(loginCard().includes('비밀번호 설정·찾기'));mode='login';
assert.equal(normSchool('초등학교 · 3학년').room,'초등');
assert.equal(normSchool('초등학교 · 3학년').sub,'3학년');
assert.equal(normFiles('국어').room,'초등');
assert.equal(normFiles('업무·서식').room,'행정');
draw=()=>{};openWriter=x=>html=x;let html='';
assert(!home().includes('data-filt='));assert(!home().includes('글 말머리'));
for(const lv of ['중등','고등'])assert(!SUB_TAGS[lv].some(x=>x.endsWith('학년')));
write('talk');assert(!html.includes('name="k"'));assert(!html.includes('미리보기'));
assert(html.includes('class="wf-native"')&&html.includes('사진·파일 추가')&&html.includes('multiple accept='));
for(const boardId of ['talk','grade','files','qna','meet','union']){write(boardId);assert(!html.includes('name="no"'));assert(!html.includes('name="noAll"'));assert(html.includes('id="legacyLink" hidden'));assert(!html.includes('참고 링크 추가'))}
assert(L('https://example.com').includes('href="https://example.com"'));

const oldRole=S.me.role;S.me.role='admin';
for(const b of ['qna','meet','union']){write(b);assert(html.includes('name="no"'));assert(html.includes('name="noAll"'))}
S.me.role=oldRole;
assert.equal(displayCat('talk','고민'),'도란도란');
assert.equal(displayCat('grade','중등 · 2학년'),'중등');
for(const k of ['grade','files']){
  for(const rm of B[k].rooms){
    cur=roomPath(k,rm);filt=roomChoice();assert.equal(filt,rm);
    write(k);assert(html.includes('name="room" value="'+rm+'"'));
    assert(board(k).includes('글쓰기'));assert(channelNav(k).includes(roomPath(k,rm)));
  }
}
for(const k of ['qna','meet']){
  cur='#/b/'+k;filt=roomChoice();assert.equal(filt,'전체');
  write(k);assert(html.includes('name="k"'));assert(board(k).includes('글쓰기'));
}
// 교원단체 전용 게시판: 공통 메뉴, 모바일/PC 글쓰기, 일반 회원 조회·검색·상세.
cur='#/b/union';filt=roomChoice();assert.equal(filt,'전체');
assert.equal(pageScope().k,'union');
const unionNav=channelNav('union');assert(unionNav.indexOf('묻고 답하기</a>')<unionNav.indexOf('교원단체</a>'));assert(unionNav.includes('href="#/b/union" class="here"'));
assert(board('union').includes('교원단체 관련 글은 이 게시판에서만 작성할 수 있습니다.'));
assert(!board('union').includes('data-filt='));
write('union');assert(html.includes('name="b" value="union"')&&html.includes('name="k" value="교원단체"')&&html.includes('name="t"'));
const unionRow=mapPostRow({id:'union-check',board:'union',category:'교원단체',title:'단체 활동 안내',body:'교원단체 의견',created_at:new Date().toISOString(),updated_at:new Date().toISOString(),author_name:'꼼꼼노트',author_region:'완주'});
S.posts.push(unionRow);
assert.equal(unionRow.b,'union');assert(inB('union').some(p=>p.id==='union-check'));assert(!inB('talk').some(p=>p.id==='union-check'));
assert(board('union').includes('단체 활동 안내'));assert(searchView('단체 활동 안내').includes('#/p/union-check'));assert(detail('union-check').includes('단체 활동 안내'));
S.posts.pop();
assert(schema.includes("board in ('talk','grade','work','qna','files','meet','union')"));
assert(welcomeHTML.includes('<dt>교원단체</dt>'));
assert(indexHTML.includes('id="i-union"'));
cur='#/';
// 업무가방 게시판 제거: 메뉴·홈·검색·글쓰기 어디에도 노출되지 않고, 옛 글·옛 주소는 자료실로 안전하게 이어진다.
assert(!('work' in B));assert.deepEqual(Object.keys(B),['talk','grade','qna','files','meet','union']);
assert(!fs.readFileSync('index.html','utf8').includes('i-work'));
assert(S.posts.length>0 && S.posts.every(p=>B[p.b]));assert(!S.posts.some(p=>p.id==='n_work'));
for(const k of Object.keys(B)){const nav=channelNav(k);assert(!nav.includes('업무가방')&&!nav.includes('#/b/work'))}
assert(!home().includes('업무가방'));assert(!board('files').includes('업무가방'));assert(!searchView('선생님').includes('업무가방'));
cur='#/b/files';write('files');assert(!html.includes('업무가방'));assert(html.includes('name="b" value="files"'));
write('work');assert(!html.includes('업무가방'));assert(html.includes(B.talk.n));
cur='#/b/work';assert(redirectRetired());assert.equal(cur,'#/b/files');
cur='#/b/work/교무';assert(redirectRetired());assert.equal(cur,'#/b/files');
cur='#/b/files';assert(!redirectRetired());
const legacy=mapPostRow({id:'lw1',board:'work',category:'에듀파인·예산',title:'품의 확인',body:'본문',created_at:new Date().toISOString(),updated_at:new Date().toISOString(),author_name:'꼼꼼노트',author_region:'완주'});
assert.equal(legacy.b,'files');assert.equal(boardKey('work'),'files');assert.equal(boardKey('files'),'files');assert.equal(boardKey('nope'),'talk');
assert(rowp(legacy).includes('에듀파인·예산')&&rowp(legacy).includes('tag c4'));assert(post(legacy).includes('자료실'));assert(!post(legacy).includes('업무가방'));
S.posts.push(legacy);originList=null;assert(detail('lw1').includes('품의 확인')&&detail('lw1').includes('#/b/files'));
legacy.u='https://example.com/old';write('files',legacy);assert(html.includes('에듀파인·예산'));assert(html.includes('name="b" value="files"'));assert(html.includes('id="legacyLink" >')&&html.includes('value="https://example.com/old"'));assert(html.includes('자료 출처 (선택)'));
S.posts.pop();cur='#/';
const data={body:'**굵게** ==강조==',tags:'#단원',source:'직접 제작',solved:'',grade:'3학년'};
assert.deepEqual(unpack(pack(data)),data);
assert(rich(pack(data)).includes('<strong>굵게</strong>'));
const p={id:'test',x:pack(data),b:'files',k:'초등 · 3학년',t:'자료',files:[{name:'가나다.pdf',ext:'pdf'}],own:true,cm:[]};
assert(matchesSearch(p,'가나다'));assert(matchesSearch(p,'PDF   자료'));assert(!matchesSearch(p,'PDF 수학'));
p.b='qna';p.k='학급운영';S.posts.push(p);
resolvePost('test','cm1');assert.equal(statusOf(p),'해결 완료');
resolvePost('test','');assert.equal(statusOf(p),'답변 대기');
assert(!channelNav('talk').includes('즐겨찾기'));authState.user={id:'another'};
const f={id:'cf',elements:{x:{value:'자동임시저장'},k:{value:'일상'}}};
storeDraft(f);f.elements.x.value='';assert(autoRestoreDraft(f,'talk',''));assert.equal(f.elements.x.value,'자동임시저장');
const edit={id:'wf',dataset:{version:'1'},elements:{pid:{value:'post9'},b:{value:'talk'},x:{value:'수정 본문'}}};
storeDraft(edit);edit.elements.x.value='';assert(autoRestoreDraft(edit,'talk'));assert.equal(edit.elements.x.value,'수정 본문');
edit.dataset.version='2';assert(!autoRestoreDraft(edit,'talk'));
assert(rowp({...p,b:'files'}).includes('가나다.pdf'));
closeSheet=()=>{};cur='#/search/pdf';lim=45;searchBoard='files';go('#/p/test');assert.equal(scrollY,0);go(originList.url,true);assert.equal(scrollY,325);assert.equal(lim,45);assert.equal(searchBoard,'files');
stageFiles([{name:'image.png',size:100}]);assert.equal(wfStagedFiles.length,1);
assert(!board('files').match(/kindSel|data-order|data-pin/));
assert(!home().match(/data-order|data-pin/));
S.posts.push({...p,no:1,id:'nt1',t:'저작권 안내'});
searchBoard='';assert(searchView('저작권').includes('#/p/nt1'));
assert(channelNav('files').includes('스크랩 보관함'));
const reg=REG.find(x=>x!==S.me.r);
const remote={...p,b:'meet',id:'out',k:reg,t:'타시군모임'};
assert(boardAside([remote]).includes('타시군모임'));
const nearby={...remote,id:'near',k:S.me.r,t:'내시군모임'};
assert(boardAside([remote,nearby]).includes('내시군모임'));
assert(!boardAside([remote,nearby]).includes('타시군모임'));
cur='#/b/meet';filt=roomChoice();write('meet');assert(html.includes(S.me.r+'<')&&html.includes('selected'));
putPref('edit:test',{x:'수정'});wfExistingFiles=[];wfRemovedPaths=['old'];wfStagedFiles=[{name:'new.pdf'}];
resetEditedPost({elements:{pid:{value:'test'}},dataset:{}});
assert.equal(readPref('edit:test',null),null);assert.deepEqual(wfExistingFiles,p.files);
assert.equal(wfStagedFiles.length+wfRemovedPaths.length,0);assert(html.includes('원문으로'));
location.hash=cur;scrollY=481;enterWriter();const visitToken=history.state.jbsWrite;
enterWriter();assert.equal(history.state.jbsWrite,visitToken);
writer={dataset:{busy:'1'}};history.state=null;syncHash();assert.equal(history.state.jbsWrite,visitToken);
delete writer.dataset.busy;history.state=null;scrollY=0;syncHash();assert.equal(scrollY,481);assert.equal(writer,null);
enterWriter();writer={dataset:{}};finishWriter();assert(!history.state?.jbsWrite);
console.log('PASS',B.grade.rooms.length,B.files.rooms.length);
`);

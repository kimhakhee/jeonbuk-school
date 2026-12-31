const fs=require('fs'),assert=require('assert/strict');
const js=fs.readFileSync('index.html','utf8').split('<script>').pop().split('</script>')[0];
const m=new Map(),localStorage={getItem:k=>m.get(k)??null,setItem:(k,v)=>m.set(k,String(v)),removeItem:k=>m.delete(k)};
const history={replaceState(s){this.state=s},pushState(s){this.state=s}},self={},top=self;let scrollY=325;const scrollTo=(x,y)=>{scrollY=y};
const window={},location={hash:'#/b/files/초등'},addEventListener=()=>{},document={addEventListener,querySelector:()=>({elements:{},dataset:{},addEventListener,showModal(){}})};
eval(js.slice(0,js.indexOf("addEventListener('popstate'"))+`
assert(validNick('우리쌤'));assert(!validNick('전북쌤'));assert(!validNick('IlIl01'));assert(!validNick('가가가가'));assert(!validNick('학교학교학교'));
assert(!loginCard().includes('name="remember" checked'));
rememberEmail('example@jbedu.kr');initRemember();assert(loginCard().includes('example@jbedu.kr'));assert(authState.remember);
rememberEmail('');initRemember();assert(!loginCard().includes('example@jbedu.kr'));assert(!authState.remember);
assert(!home().includes('name="anon"'));assert(channelNav('talk').includes('익명 제보함'));
assert(mTodoBar().includes('생활기록부 한 번 더 살펴보기'));
assert.deepEqual(B.grade.rooms,['유치원','초등','중등','고등']);
assert.deepEqual(B.files.rooms,['유치원','초등','중등','고등']);
assert.equal(normSchool('초등학교 · 3학년').room,'초등');
assert.equal(normSchool('초등학교 · 3학년').sub,'3학년');
assert.equal(normFiles('국어').room,'초등');
assert.equal(normFiles('업무·서식').room,'행정');
draw=()=>{};openWriter=x=>html=x;let html='';
assert(!home().includes('data-filt='));assert(!home().includes('글 말머리'));
for(const lv of ['중등','고등'])assert(!SUB_TAGS[lv].some(x=>x.endsWith('학년')));
write('talk');assert(!html.includes('name="k"'));assert(!html.includes('미리보기'));
for(const boardId of ['qna','meet']){write(boardId);assert(!html.includes('name="no"'));assert(!html.includes('name="noAll"'))}

const oldRole=S.me.role;S.me.role='admin';
for(const b of ['qna','meet']){write(b);assert(html.includes('name="no"'));assert(html.includes('name="noAll"'))}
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
for(const k of ['work','qna','meet']){
  cur='#/b/'+k;filt=roomChoice();assert.equal(filt,'전체');
  write(k);assert(html.includes('name="k"'));assert(board(k).includes('글쓰기'));
}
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

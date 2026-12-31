const fs=require('fs'),assert=require('assert/strict')
const js=fs.readFileSync('index.html','utf8').split('<script>').pop().split('</script>')[0]
const m=new Map(),localStorage={getItem:k=>m.get(k),setItem:(k,v)=>m.set(k,v),removeItem:k=>m.delete(k)}
const window={},location={hash:'#/b/files/국어'},addEventListener=()=>{},document={addEventListener,querySelector:()=>({addEventListener,showModal(){}})}
eval(js.slice(0,js.indexOf("addEventListener('popstate'"))+`
assert(validNick('우리쌤'));assert(!validNick('전북쌤'));assert(!validNick('IlIl01'));assert(!validNick('가가가가'));assert(!validNick('학교학교학교'))
assert(!loginCard().includes('name="remember" checked'))
rememberEmail('example@jbedu.kr');initRemember();assert(loginCard().includes('example@jbedu.kr'));assert(authState.remember)
rememberEmail('');initRemember();assert(!loginCard().includes('example@jbedu.kr'));assert(!authState.remember)
assert(!home().includes('name="anon"'));assert(channelNav('talk').includes('익명 제보함'))
draw=()=>{};dlg=x=>html=x;let html='';
filt=roomChoice();assert.equal(filt,'국어')
assert(board('files').includes('파일명'));assert(home().includes('오늘 인기'))
for(const k of Object.keys(B)){
 if(k==='talk')continue
 for(const c of (k==='grade'?classes():B[k].cat)){
 cur=roomPath(k,c);filt=roomChoice();assert.equal(filt,c)
 write(k);assert(html.includes('초안 불러오기'));assert(html.includes('name="k" value="'+c+'"'));assert(!html.includes('분류 변경'))
 assert(board(k).includes('글쓰기'));assert(channelNav(k).includes(roomPath(k,c)))
 }}
const data={body:'**굵게** ==강조==',tags:'#단원',source:'교사',solved:'',grade:'1학년'}
assert.deepEqual(unpack(pack(data)),data)
assert(rich(pack(data)).includes('<strong>굵게</strong>'))
const p={id:'test',x:pack(data),b:'files',files:[{name:'가나다.pdf',ext:'pdf'}],own:true,cm:[]}
assert(matches(p,'가나다','파일명'));assert(matches(p,'단원','태그'));gradeFilter='1학년';kindFilter='PDF';assert(filtered(p));gradeFilter='2학년';assert(!filtered(p))
p.b='qna';S.posts.push(p);resolvePost('test','cm1');assert.equal(statusOf(p),'해결 완료');resolvePost('test','');assert.equal(statusOf(p),'답변 대기')
putPref('favs',[['files','국어']]);assert(favorites().includes('국어'));authState.user={id:'another'};assert(!favorites())
const f={id:'cf',elements:{x:{value:'임시저장'},k:{value:'일상'},anon:{type:'checkbox',checked:true}},querySelector:()=>null}
toast=()=>{};storeDraft(f);f.elements.x.value='';recover(f);assert.equal(f.elements.x.value,'임시저장')
authState.user={id:'other'};assert(!readPref('quick',null))
console.log('PASS',classes().length,B.files.cat.length)
`)

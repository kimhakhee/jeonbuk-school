// YouTube 링크 미리보기(라이트 임베드) 회귀 검증: URL 파싱·허용 도메인·XSS 방어·렌더 위치·클릭 시 iframe 교체
const fs=require('fs'),assert=require('assert/strict');
const htmlFile=fs.readFileSync('index.html','utf8');
const js=htmlFile.split('<script>').pop().split('</script>')[0];
const m=new Map(),localStorage={getItem:k=>m.get(k)??null,setItem:(k,v)=>m.set(k,String(v)),removeItem:k=>m.delete(k)};
const history={replaceState(s){this.state=s},pushState(s){this.state=s}},self={},top=self;let scrollY=0;const scrollTo=(x,y)=>{scrollY=y};
const window={},location={hash:'#/'};let clickHandler=null;
const document={addEventListener:(t,fn)=>{if(t==='click')clickHandler=fn},querySelector:()=>({elements:{},dataset:{},addEventListener,showModal(){}})};

eval(js.slice(0,js.indexOf("addEventListener('popstate'"))+`
(async()=>{
// 1) 유효 URL 5종 + 추가 허용 형식
assert.equal(ytId('https://www.youtube.com/watch?v=dQw4w9WgXcQ'),'dQw4w9WgXcQ');
assert.equal(ytId('https://www.youtube.com/watch?v=dQw4w9WgXcQ&t=42s&si=abc&feature=share'),'dQw4w9WgXcQ');
assert.equal(ytId('https://www.youtube.com/watch?si=abc&t=10&v=dQw4w9WgXcQ'),'dQw4w9WgXcQ');
assert.equal(ytId('https://m.youtube.com/watch?v=dQw4w9WgXcQ'),'dQw4w9WgXcQ');
assert.equal(ytId('https://youtube.com/watch?v=dQw4w9WgXcQ'),'dQw4w9WgXcQ');
assert.equal(ytId('http://www.youtube.com/watch?v=dQw4w9WgXcQ'),'dQw4w9WgXcQ');
assert.equal(ytId('  https://youtu.be/dQw4w9WgXcQ  '),'dQw4w9WgXcQ');
assert.equal(ytId('https://youtu.be/dQw4w9WgXcQ?si=xyz&t=10'),'dQw4w9WgXcQ');
assert.equal(ytId('https://www.youtube.com/shorts/abcDEF_-123'),'abcDEF_-123');
assert.equal(ytId('https://www.youtube.com/shorts/abcDEF_-123?feature=share'),'abcDEF_-123');
assert.equal(ytId('https://www.youtube.com/embed/abcDEF_-123'),'abcDEF_-123');
assert.equal(ytId('https://www.youtube-nocookie.com/embed/abcDEF_-123'),'abcDEF_-123');
assert.equal(ytId('https://www.youtube.com/live/abcDEF_-123?si=1'),'abcDEF_-123');
assert.equal(ytId('https://www.youtube.com/watch?v=dQw4w9WgXcQ/'),'');

// 2) 악성·비허용 URL은 절대 임베드하지 않음
const bad=[
 'javascript:alert(1)','JaVaScRiPt:alert(1)','data:text/html,<script>alert(1)</script>','vbscript:msgbox(1)',
 'https://evil.com/watch?v=dQw4w9WgXcQ','https://youtube.com.evil.com/watch?v=dQw4w9WgXcQ','https://evil.com/youtu.be/dQw4w9WgXcQ',
 'https://evil.com/?u=https://youtu.be/dQw4w9WgXcQ','https://www.youtube.com@evil.com/watch?v=dQw4w9WgXcQ',
 'https://user:pass@www.youtube.com/watch?v=dQw4w9WgXcQ','https://www.youtube.com:8443/watch?v=dQw4w9WgXcQ',
 'ftp://www.youtube.com/watch?v=dQw4w9WgXcQ','//www.youtube.com/watch?v=dQw4w9WgXcQ','www.youtube.com/watch?v=dQw4w9WgXcQ',
 'https://www.youtube.com/watch?v=short','https://www.youtube.com/watch?v=dQw4w9WgXc','https://www.youtube.com/watch?v=dQw4w9WgXcQQ',
 'https://www.youtube.com/watch?v=dQw4w9WgXcQ%3Cscript%3E','https://www.youtube.com/watch?v=dQw4w9WgXcQ%20',
 'https://www.youtube.com/watch?v=dQw4w9WgXc$','https://www.youtube.com/watch?v=dQw4w9WgXcQ&v=abcdefghijk',
 'https://www.youtube.com/watch?v=','https://www.youtube.com/watch?v','https://www.youtube.com/watch?V=dQw4w9WgXcQ',
 'https://www.youtube.com/playlist?list=dQw4w9WgXcQ','https://www.youtube.com/channel/dQw4w9WgXcQ',
 'https://www.youtube.com/','https://youtu.be/','https://youtu.be/dQw4w9WgXcQ/extra','https://youtu.be/dQw4w9WgXc/extra',
 'https://www.youtube-nocookie.com/watch?v=dQw4w9WgXcQ','https://www.youtube.com/embed/dQw4w9WgXcQ/extra',
 'https://www.youtube.com/watch?v=dQw4w9WgXcQ" onload="alert(1)','https://www.youtube.com/watch?v=<script>alert(1)</script>',
 '',
];
for(const u of bad)assert.equal(ytId(u),'', 'must reject: '+u);

// 3) 본문에서 추출·중복 제거·한도
const A='aaaaaaaaaaa',B='bbbbbbbbbbb',C='ccccccccccc',D='ddddddddddd';
const idsFromBody=ytIdsFrom('첫 영상 https://youtu.be/'+A+' 입니다. 둘째는 **https://www.youtube.com/watch?v='+B+'&t=3s** 이고 또 https://youtu.be/'+A+'?si=z (중복)');
assert.deepEqual(idsFromBody,[A,B]);
assert.deepEqual(ytIdsFrom('https://m.youtube.com/watch?v='+C+'.'),[C]);
assert.deepEqual(ytIdsFrom('https://evil.com/watch?v='+A+' https://youtube.com.evil.com/watch?v='+B),[]);
const many={id:'yt1',b:'files',k:'초등',t:'영상 모음',u:'https://www.youtube.com/watch?v='+A,files:[],own:true,cm:[],
  x:'https://youtu.be/'+B+' 그리고 https://www.youtube.com/shorts/'+C+' 그리고 https://youtu.be/'+D+' 그리고 https://youtu.be/'+A};
assert.deepEqual(ytList(many,3),[A,B,C]);
assert.deepEqual(ytList(many,1),[A]);
assert.deepEqual(ytList({u:'https://evil.com/watch?v='+A,x:'javascript:alert(1) https://evil.com/watch?v='+B},3),[]);
assert.equal(ytHtml({x:'https://evil.com/watch?v='+A}),'');

// 4) 라이트 임베드 마크업: 초기에는 iframe 없음, 썸네일 버튼 + 별도 새 창 링크(중첩 <a> 없음)
const one=ytHtml(many,1);
assert(!one.includes('<iframe'),'light embed must not render iframe initially');
assert(one.includes('<button type="button" class="yt-lite" data-yt="'+A+'" aria-label="YouTube 영상 재생">'));
assert(one.includes('src="https://i.ytimg.com/vi/'+A+'/hqdefault.jpg"'));
assert(one.includes('loading="lazy"')&&one.includes('referrerpolicy="no-referrer"'));
assert(one.includes('</button><a class="yt-open" href="https://www.youtube.com/watch?v='+A+'" target="_blank" rel="noopener noreferrer"'));
assert(one.indexOf('</button>')<one.indexOf('<a class="yt-open"'),'anchor must be outside the button');
assert(!/<button[^>]*>(?:(?!<\\/button>).)*<a /s.test(one),'no <a> nested inside <button>');
assert(one.includes('<svg viewBox="0 0 24 24"'),'play icon svg present');

// 5) 표시 위치와 개수: 홈 피드 카드 1개, 게시판 목록 1개, 상세 최대 3개
const feed=post(many,false,true);
assert.equal((feed.match(/class="yt-lite"/g)||[]).length,1,'feed card shows only first video');
assert(/<a class="txt clip"[^>]*>[^<]*<\\/a><div class="yt-list"/.test(feed),'feed preview sits outside the text link');
const row=rowp({...many,b:'grade',k:'초등',a:'쌤',r:'전주',ts:Date.now(),l:0,cc:0});
assert(row.startsWith('<div class="bl-row'),'board row wrapped in .bl-row');
assert.equal((row.match(/class="yt-lite"/g)||[]).length,1);
const rowAnchor=row.slice(row.indexOf('<a '),row.indexOf('</a>')+4);
assert(!rowAnchor.includes('<button'),'board row thumbnail is not nested inside the row anchor');
assert(row.indexOf('</a>')<row.indexOf('class="yt-list"'),'board preview sits below the row link');
S.posts.push(many);
assert.equal((detail('yt1').match(/class="yt-lite"/g)||[]).length,3,'detail shows up to 3 videos');
assert(detail('yt1').includes('yt-list multi'),'multiple previews use grid');
assert(detail('yt1').indexOf('data-yt="'+D+'"')<0,'4th video omitted in detail');
S.posts.pop();

// 6) 참고 링크가 YouTube면 중복 링크 바 대신 미리보기+새 창 링크만, 일반 링크는 기존 그대로
assert(!post(many,true).includes('class="att"'),'YouTube link_url is not duplicated as raw link bar');
assert.equal((post(many,true).match(/class="yt-lite"/g)||[]).length,3);
const plain={...many,u:'https://example.com/docs',x:'유튜브 없음'};
assert(post(plain,true).includes('class="att" href="https://example.com/docs"'));
assert(!post(plain,true).includes('yt-lite'));
assert(rowp(plain).includes('data-row')&&!rowp(plain).includes('yt-lite'));

// 7) XSS 방어: 본문의 HTML은 계속 이스케이프, 조작된 data-yt/링크 주입 불가
const xss={...many,u:'javascript:alert(1)',x:'<img src=x onerror=alert(1)> https://www.youtube.com/watch?v='+A+'"><script>alert(2)</script>'};
const xssHtml=post(xss,true);
assert(!xssHtml.includes('<img src=x'),'raw HTML escaped');
assert(!xssHtml.includes('<script>alert(2)'),'raw script tag escaped');
assert(xssHtml.includes('data-yt="'+A+'"'));
assert(!/data-yt="[^"]*[^A-Za-z0-9_"-]/.test(xssHtml),'data-yt only holds 11-char ID');

// 8) 클릭 동작: .yt-lite 클릭 -> 기본동작·버블링 차단, nocookie iframe으로 그 자리 교체
let replaced=null,added=[];const frameAttrs={};
const card={classList:{add:c=>added.push(c)}};
const btn={dataset:{yt:A},closest:s=>s==='.yt-lite'?btn:s==='.yt-card'?card:null,replaceWith:n=>{replaced=n}};
document.createElement=tag=>({tagName:tag.toUpperCase(),setAttribute(k,v){frameAttrs[k]=v}});
let prevented=false,stopped=false;
await clickHandler({target:{closest:s=>s==='.yt-lite'?btn:null},preventDefault(){prevented=true},stopPropagation(){stopped=true}});
assert(prevented&&stopped,'click must preventDefault and stopPropagation');
assert(replaced&&replaced.tagName==='IFRAME');
assert.equal(replaced.src,'https://www.youtube-nocookie.com/embed/'+A+'?autoplay=1&rel=0');
assert(replaced.allow.includes('autoplay')&&replaced.allow.includes('encrypted-media')&&replaced.allow.includes('picture-in-picture'));
assert.equal(replaced.allowFullscreen,true);
assert.equal(replaced.loading,'lazy');
assert.equal(replaced.title,'YouTube 영상');
assert.deepEqual(added,['playing']);

// 조작된 data-yt이면 iframe을 만들지 않는다
let badReplace=false;
const evilBtn={dataset:{yt:'x" onload="alert(1)'},closest:s=>s==='.yt-lite'?evilBtn:null,replaceWith:()=>{badReplace=true}};
await clickHandler({target:{closest:s=>s==='.yt-lite'?evilBtn:null},preventDefault(){},stopPropagation(){}});
assert(!badReplace,'invalid data-yt must not be embedded');

// 9) CSP 메타 태그: YouTube 썸네일·iframe과 Supabase·폰트를 허용하고 메타 미지원 지시어는 없음
const cspM=(htmlFile.match(/<meta[^>]+http-equiv="Content-Security-Policy"[^>]+content="([^"]+)"/i)||[])[1]||'';
assert(cspM,'CSP meta tag exists');
for(const need of ["default-src 'self'","script-src 'self' 'unsafe-inline' https://cdn.jsdelivr.net","style-src 'self' 'unsafe-inline' https://fonts.googleapis.com","font-src 'self' https://fonts.gstatic.com","img-src 'self' data: blob: https://i.ytimg.com https://*.supabase.co","connect-src 'self' https://*.supabase.co wss://*.supabase.co","frame-src https://www.youtube-nocookie.com","object-src 'none'","base-uri 'self'","form-action 'self'"])assert(cspM.includes(need),'CSP missing '+need);
assert(!/frame-ancestors|report-uri|report-to|sandbox/i.test(cspM),'CSP meta must not contain unsupported directives');
assert(htmlFile.includes('<link rel="preconnect" href="https://fonts.googleapis.com">')&&htmlFile.includes('<link rel="preconnect" href="https://fonts.gstatic.com" crossorigin>'),'font preconnect links');
console.log('PASS youtube-preview');
})().catch(e=>{console.error(e);process.exit(1)});
`);

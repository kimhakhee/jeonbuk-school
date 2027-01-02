'use strict';
(() => {
  const $=id=>document.getElementById(id);
  const gate=$('gate'), reader=$('reader'), status=$('status'), feedStatus=$('feedStatus'), posts=$('posts'), more=$('more'), login=$('login'), email=$('email'), board=$('board'), logout=$('logout');
  const cfg=window.JBSCHOOL_CONFIG;
  if(!cfg||!window.supabase){status.textContent='인증 서버에 연결하지 못했습니다. 잠시 후 다시 시도해 주세요.';return;}
  // Isolated session: an operator can use the ordinary membership app in another tab.
  const sb=window.supabase.createClient(cfg.supabaseUrl,cfg.supabaseAnonKey,{auth:{storage:window.sessionStorage,storageKey:'jbs-monitor-auth',persistSession:true,autoRefreshToken:true,detectSessionInUrl:true}});
  const names={talk:'도란도란',meet:'지역 모임',grade:'학교급',files:'자료실',qna:'묻고 답하기',union:'교원단체'};
  const fmt=d=>d?new Date(d).toLocaleString('ko-KR',{timeZone:'Asia/Seoul',dateStyle:'short',timeStyle:'short'}):'';
  function el(tag,cls,text){const x=document.createElement(tag);if(cls)x.className=cls;if(text!=null)x.textContent=String(text);return x}
  function visibleBody(s){s=String(s||'');const marker='\n\n[전북스쿨 정보]\n',p=s.lastIndexOf(marker);if(p<0)return s;const fields=s.slice(p+marker.length).split('\n');return fields.every(l=>/^(태그|출처|대상|해결): /.test(l))?s.slice(0,p):s}
  let offset=0, generation=0, busy=false, available=false;
  function clear(){generation++;busy=false;offset=0;posts.replaceChildren();more.hidden=true;feedStatus.textContent='';}
  function gated(message){available=false;clear();reader.hidden=true;gate.hidden=false;logout.hidden=true;status.textContent=message;}
  function allowed(){gate.hidden=true;reader.hidden=false;logout.hidden=false;available=true;}
  async function checkAccess(){
    const {data:{session},error}=await sb.auth.getSession();
    if(error||!session){gated('지정된 이메일로 인증해 주세요.');return}
    const {data,error:err}=await sb.rpc('monitor_access');
    if(err||data!==true){await sb.auth.signOut({scope:'local'});gated('열람 권한이 없습니다. 지정 담당자에게만 제공됩니다.');return}
    allowed();await load(true);
  }
  login.addEventListener('submit', async e=>{
    e.preventDefault();const btn=login.querySelector('button');if(btn.disabled)return;btn.disabled=true;
    try{
      // Exact allowlist enforced by database; marker prevents ordinary new teachers signing up here.
      const {error}=await sb.auth.signInWithOtp({email:email.value.trim().toLowerCase(),options:{emailRedirectTo:location.origin+location.pathname,shouldCreateUser:true,data:{jbs_monitor_signup:true}}});
      status.textContent=error?'인증 메일을 요청하지 못했습니다. 지정 이메일을 확인하고 잠시 후 다시 시도해 주세요.':'메일을 확인하고 최신 인증 링크를 열어 주세요.';
    }catch{status.textContent='연결을 확인한 뒤 다시 시도해 주세요.'}finally{btn.disabled=false}
  });
  function article(p,token){
    const card=el('article','card'), meta=el('div','meta',[names[p.board]||'게시글',p.author_name,fmt(p.created_at)].filter(Boolean).join(' · '));
    card.append(meta);if(p.title)card.append(el('h2','post-title',p.title));card.append(el('p','body',visibleBody(p.body)));
    const box=el('section','comments'),button=el('button','secondary','댓글 열람'),commentList=el('div');box.append(commentList,button);card.append(box);
    let commentOffset=0,loading=false;
    button.addEventListener('click',async()=>{
      if(loading||!available||token!==generation)return;loading=true;button.disabled=true;
      try{const {data,error}=await sb.rpc('monitor_comments',{p_id:p.id,p_offset:commentOffset});
        if(token!==generation||!available)return;if(error)throw error;
        const rows=Array.isArray(data)?data:[];
        if(!rows.length&&!commentOffset)commentList.append(el('p','note','표시할 댓글이 없습니다.'));
        rows.slice(0,50).forEach(c=>{const item=el('div','comment');item.append(el('div','meta',[c.author_name,fmt(c.created_at)].filter(Boolean).join(' · ')),el('p','',c.body));commentList.append(item)});
        commentOffset+=Math.min(rows.length,50);button.hidden=rows.length<=50;button.textContent='댓글 더 보기';
      }catch{if(token===generation)commentList.replaceChildren(el('p','note','댓글 열람에 실패했습니다. 다시 시도해 주세요.'))}
      finally{loading=false;button.disabled=false}
    });
    return card;
  }
  async function load(reset=false){
    if(!available)return;
    if(reset)clear();if(busy)return;busy=true;const token=generation;more.disabled=true;feedStatus.textContent='게시글을 불러오는 중입니다.';
    try{
      const {data,error}=await sb.rpc('monitor_posts',{p_board:board.value,p_offset:offset});
      if(token!==generation||!available)return;if(error)throw error;
      const rows=Array.isArray(data)?data:[];rows.slice(0,20).forEach(p=>posts.append(article(p,token)));
      offset+=Math.min(rows.length,20);more.hidden=rows.length<=20;feedStatus.textContent=offset?'':'게시글이 없습니다.';
    }catch{if(token===generation){const {data}=await sb.rpc('monitor_access');if(data!==true){await sb.auth.signOut({scope:'local'});gated('열람 권한이 없습니다.');return}feedStatus.textContent='게시글을 불러오지 못했습니다. 새로고침해 주세요.'}}
    finally{if(token===generation){busy=false;more.disabled=false}}
  }
  board.addEventListener('change',()=>load(true));$('refresh').addEventListener('click',()=>load(true));more.addEventListener('click',()=>load());
  logout.addEventListener('click',async()=>{gated('로그아웃했습니다.');await sb.auth.signOut({scope:'local'});});
  sb.auth.onAuthStateChange((event)=>{if(event==='SIGNED_OUT')gated('다시 인증해 주세요.');if(event==='SIGNED_IN')setTimeout(checkAccess,0)});
  checkAccess().catch(()=>gated('인증 상태를 확인하지 못했습니다.'));
})();

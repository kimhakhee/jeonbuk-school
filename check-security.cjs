const assert=require('node:assert/strict'),fs=require('node:fs');
const html=fs.readFileSync('index.html','utf8');
const slice=(a,b)=>{const i=html.indexOf(a),j=html.indexOf(b,i);assert(i>=0&&j>i);return html.slice(i,j)};
const test=new Function('assert',`
let calls=[],setPass=false,saving=false,authState={user:{id:'demo'}},S={me:{status:'approved'}};
const E=x=>x,dh=x=>x,$=()=>({open:false}),toast=()=>{},allowedEmail=()=>true;
let mode,cur,history={},location={},loadRemote=async()=>calls.push('load');
const sb={auth:{getUser:async()=>({data:{user:{id:'demo',email_confirmed_at:'ok'}}}),
updateUser:async opts=>{calls.push(opts);return {}},
mfa:{challengeAndVerify:async opts=>({error:opts.code!=='123456'})}}};
${slice('let secondStep=null;', 'function gateView(')}
return (async()=>{
assert(passwordForm(true).includes('name="current"'));
assert(!passwordForm(false).includes('name="current"'));
assert(factorForm('test').includes('data-logout'));
assert(factorForm('test','data:image/svg+xml,...').includes('등록 완료'));
let alert={},f={elements:{code:{value:'123451'}},dataset:{factor:'demo'},querySelector:()=>alert,reset(){}};
secondStep='demo';await verifyFactor(f);assert.equal(secondStep,'demo');assert(!calls.length);
f.elements.code.value='123456';await verifyFactor(f);assert.equal(secondStep,null);assert.deepEqual(calls,['load']);
const fd=new Map([['pw','dummy test value'],['again','dummy test value'],['current','old test value']]);
async function change(fid){
${slice("  if(fid==='newpass'){","  if(fid==='af'){")}
}
await change('newpass');assert.equal(calls[1].current_password,fd.get('current'));
setPass=true;await change('newpass');assert(!('current_password' in calls[2]));assert.equal(calls[3],'load');
})()
`);
assert(fs.readFileSync('supabase/schema.sql','utf8').endsWith(fs.readFileSync('supabase/security.sql','utf8')));
test(assert).then(()=>console.log('PASS security forms, MFA success/failure, change and recovery'));

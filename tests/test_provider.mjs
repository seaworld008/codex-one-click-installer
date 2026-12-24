import {spawn} from 'node:child_process';
import {createServer} from 'node:http';
import {once} from 'node:events';
import {randomUUID} from 'node:crypto';
import {readFileSync} from 'node:fs';
import {join,resolve} from 'node:path';
import assert from 'node:assert/strict';

const home = process.env.CODEX_HOME;
assert.equal(resolve(home),resolve(process.env.USERPROFILE,'.codex'));
assert.match(readFileSync(join(process.env.USERPROFILE,'.kit-test'),'utf8'), /isolated/);
const token=randomUUID();
const received=[];
const server=createServer(async(req,res)=>{
  if(req.headers.authorization!=='Bearer '+token){res.writeHead(401);res.end();return}
  if(req.url==='/v1/models'){
    res.writeHead(200,{'Content-Type':'application/json'});
    res.end(JSON.stringify({data:[{id:'gpt-6.2-sol'}]}));return;
  }
  if(req.url!='/v1/responses'){res.writeHead(404);res.end();return}
  let body='';
  for await (const buf of req) body+=buf;
  if(body==='{}'){res.writeHead(400,{'Content-Type':'application/json'});res.end('{"error":"missing input"}');return}
  const ok=req.headers['x-openai-actor-authorization']==='local-image-extension' && req.headers.authorization==='Bearer '+token && JSON.parse(body).model==='gpt-6.2-sol';
  received.push(ok);
  if(!ok){res.writeHead(401);res.end();return}
  const item={type:'message',id:'msg_1',status:'completed',role:'assistant',content:[{type:'output_text',text:'KIT_OK',annotations:[]}]};
  const response={id:'resp_1',object:'response',created_at:1,model:'gpt-6.2-sol',status:'completed',output:[item]};
  res.writeHead(200,{'Content-Type':'text/event-stream'});
  for(const ev of [{type:'response.created',response:{...response,output:[],status:'in_progress'}},
     {type:'response.output_item.added',output_index:0,item:{...item,content:[],status:'in_progress'}},
     {type:'response.output_text.delta',output_index:0,content_index:0,item_id:item.id,delta:'KIT_OK'},
     {type:'response.output_item.done',output_index:0,item},{type:'response.completed',response}]){
    res.write('event: '+ev.type+'\ndata: '+JSON.stringify(ev)+'\n\n');
  }
  res.end();
});
async function run(command,args,extras={}) {
  const p=spawn(command,args,{env:{...process.env,...extras},windowsHide:true,timeout:60000});
  p.stdin.end(); let out='';
  for (const stream of [p.stdout,p.stderr]) stream.on('data',data=>{out+=data});
  const [code]=await once(p,'exit');
  assert(!out.includes(token),'Secret in subprocess output');
  if(code!==0)throw Error(out.slice(-1700));
  return out;
}
try{
  server.listen(0,'127.0.0.1');
  await once(server,'listening');
  const setup=resolve(process.argv[2]);
  const url='http://127.0.0.1:'+server.address().port+'/v1';
  const result=await run('powershell.exe',['-NoProfile','-ExecutionPolicy','Bypass','-File',setup,'-ConfigureApi'],{
    CODEX_KIT_BASE_URL:url,CODEX_KIT_API_KEY:token
  });
  assert(result.includes('PASS Responses'));
  assert(!readFileSync(join(home,'config.toml'),'utf8').includes(token));
  const configPath=join(home,'config.toml');
  const prior=readFileSync(configPath,'utf8');
  await assert.rejects(run('powershell.exe',['-NoProfile','-ExecutionPolicy','Bypass','-File',setup,'-ConfigureApi'],{
    CODEX_KIT_BASE_URL:url,CODEX_KIT_API_KEY:randomUUID()
  }),/401|403|密钥/);
  assert.equal(readFileSync(configPath,'utf8'),prior);
  console.log('PASS rejected replacement key preserved existing provider');
  const out=await run(process.env.ComSpec,['/d','/c','codex','exec','--ephemeral','--skip-git-repo-check','KIT_TEST']);
  assert(received.length>0 && received.every(Boolean) && out.includes('KIT_OK'));
  console.log('PASS Codex -> local Responses endpoint, DPAPI token, model, streamed reply');
}finally{server.close()}

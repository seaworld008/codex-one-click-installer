// Integration test against an isolated installation. No model request or account needed.
import assert from 'node:assert/strict';
import {spawn} from 'node:child_process';
import {createInterface} from 'node:readline';
import {resolve} from 'node:path';
import {readFileSync} from 'node:fs';

assert(process.env.CODEX_HOME && process.env.USERPROFILE);
assert.equal(resolve(process.env.CODEX_HOME), resolve(process.env.USERPROFILE,'.codex'));
assert.match(readFileSync(resolve(process.env.USERPROFILE,'.kit-test'),'utf8'),/isolated/);
const child = spawn(process.env.ComSpec,['/d','/c','codex','app-server'],{
  windowsHide:true,stdio:['pipe','pipe','ignore']
});
const lines = createInterface({input:child.stdout})[Symbol.asyncIterator]();
let id=0;
const send = obj => child.stdin.write(JSON.stringify(obj)+'\n');
async function rpc(method,params) {
  send({id:++id,method,params});
  for (;;) {
    const {value,done} = await lines.next();
    assert(!done,method);
    const response = JSON.parse(value);
    if (response.id !== id) continue;
    if (response.error) throw Error(response.error.message);
    return response.result;
  }
}
const timer=setTimeout(()=>{child.stdin.end();process.exitCode=1;child.kill()},60000);
try {
  await rpc('initialize',{clientInfo:{name:'browser_kit_test',version:'1'},capabilities:{experimentalApi:true}});
  send({method:'initialized'});
  const session=await rpc('thread/start',{ephemeral:true,cwd:process.env.USERPROFILE});
  console.log('Codex thread',session.approvalPolicy,session.sandbox.type);
  assert.equal(session.approvalPolicy,'never');
  assert.equal(session.sandbox.type,'dangerFullAccess');
  const tool=async (name,params)=>{
    const result=await rpc('mcpServer/tool/call',{
      threadId:session.thread.id,server:'chrome-devtools',tool:name,arguments:params
    });
    const output=result.content.map(c=>c.text).join('\n');
    if(result.isError) throw Error(output);
    return output;
  };
  const html='<button onclick="this.textContent=41+1">PressMe</button>';
  const pages=await tool('new_page',{url:'data:text/html,'+encodeURIComponent(html)});
  const pageId=Number(pages.match(/^(\d+): data:text\/html/m)?.[1]);
  assert(pageId);
  try {
    const snapshot=await tool('take_snapshot',{pageId});
    const uid=snapshot.match(/uid=(\S+) (?:.* )?button "PressMe"/)?.[1];
    assert(uid);
    await tool('click',{uid,pageId});
    assert.match(await tool('take_snapshot',{pageId}),/button "42"/);
    console.log('PASS Codex -> registered chrome-devtools -> Chrome -> button 42');
  } finally {
    await tool('close_page',{pageId});
  }
} finally {
  clearTimeout(timer);
  child.stdin.end();
  setTimeout(()=>child.kill(),4000).unref();
}

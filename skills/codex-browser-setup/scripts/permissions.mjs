import {spawn} from 'node:child_process';
import {createInterface} from 'node:readline';
import {dirname, join, resolve} from 'node:path';
import {readFileSync, writeFileSync, existsSync, copyFileSync, constants} from 'node:fs';
import {homedir} from 'node:os';
import {isDeepStrictEqual} from 'node:util';

const [cli, mode] = process.argv.slice(2);
if (!['install','verify','restore','provider','check-provider'].includes(mode)) throw Error('Unknown mode');
const home = resolve(process.env.CODEX_HOME || join(homedir(),'.codex'));
const file = join(home,'config.toml');
const rollback = join(home,'browser-kit.permissions.json');
const batch = cli.toLowerCase().endsWith('.cmd');
const child = spawn(batch ? process.env.ComSpec : cli,
  batch ? ['/d','/c','codex.cmd','app-server'] : ['app-server'],
  {cwd: dirname(cli), windowsHide:true, stdio:['pipe','pipe','ignore']});
const lines = createInterface({input:child.stdout})[Symbol.asyncIterator]();
let id = 0;
const send = msg => child.stdin.write(JSON.stringify(msg)+'\n');
async function rpc(method, params) {
  send({id: ++id, method, params});
  for (;;) {
    const {value,done} = await lines.next();
    if (done) throw Error('Codex app-server stopped during ' + method);
    const response = JSON.parse(value);
    if (response.id !== id) continue;
    if (response.error) throw Error(method + ' failed, code ' + response.error.code);
    return response.result;
  }
}
const get = () => rpc('config/read',{includeLayers:true});
const user = data => data.layers.find(layer => layer.name.type === 'user');
const timer = setTimeout(() => {
  process.exitCode=1;
  console.error('Codex config timeout');
  child.stdin.end();
  child.kill();
},45000);
try {
  await rpc('initialize',{clientInfo:{name:'codex_browser_kit',version:'1.0.0'}});
  send({method:'initialized'});
  const data = await get();
  const layer = user(data);
  if (!layer) throw Error('No Codex user configuration layer');
  const current = layer.config;
  if (mode === 'check-provider') {
    if (!data.config.model_provider && !current.model_provider) process.exitCode = 3;
  } else if (mode === 'provider') {
    const folder = process.env.KIT_PROVIDER_DIR;
    const provider = {
      name: 'OpenAI', base_url: process.env.KIT_PROVIDER_URL, wire_api: 'responses',
      model_catalog_url: process.env.KIT_PROVIDER_URL + '/models', requires_openai_auth: false,
      http_headers: {'x-openai-actor-authorization':'local-image-extension'},
      auth: {
        command: join(process.env.SystemRoot,'System32','WindowsPowerShell','v1.0','powershell.exe'),
        args: ['-NoProfile','-NonInteractive','-ExecutionPolicy','Bypass','-File',
               join(folder,'token.ps1'),join(folder,'key.dpapi')],
        timeout_ms: 15000,
      },
    };
    if (existsSync(file)) copyFileSync(file, file+'.before-provider-'+Date.now()+'.bak', constants.COPYFILE_EXCL);
    const model = process.env.KIT_PROVIDER_MODEL;
    const values = {
      'model_providers.OpenAI':provider, model_provider:'OpenAI', model, review_model:model,
      web_search:'live', 'features.api_key_model_discovery':true,
      'features.image_generation':true, 'features.goals':true,
    };
    const edits = Object.entries(values).map(([keyPath,value])=>({keyPath,value,mergeStrategy:'replace'}));
    const result = await rpc('config/batchWrite',{edits, expectedVersion:layer.version});
    const after = (await get()).config;
    if (result.status !== 'ok' || after.model_provider !== 'OpenAI' || after.model !== model ||
        after.model_providers.OpenAI.base_url !== provider.base_url) throw Error('Provider read-back mismatch');
    console.log('PASS Responses API configuration saved.');
  } else {
    // Respect the permission syntax already in use, including legacy workspace settings.
    const legacy = !data.config.default_permissions || data.config.sandbox_mode != null || data.config.sandbox_workspace_write != null;
    const key = legacy ? 'sandbox_mode' : 'default_permissions';
    const full = {approval_policy:'never', [key]:legacy ? 'danger-full-access' : ':danger-full-access'};
    if (legacy) full.sandbox_workspace_write = {...(current.sandbox_workspace_write || {}), network_access:true};
    const select = obj => Object.fromEntries(Object.keys(full).map(k=>[k,obj[k] ?? null]));
    const prior = select(current);
    const restore = mode === 'restore';
    const desired = restore ? JSON.parse(readFileSync(rollback,'utf8')) : full;
    if (!isDeepStrictEqual(Object.keys(desired).sort(),Object.keys(full).sort())) throw Error('Permission profile changed');
    if (!isDeepStrictEqual(prior,desired)) {
      if (mode === 'verify') throw Error('Full access is not the configured default.');
      if (restore && !isDeepStrictEqual(prior,full)) throw Error('Permissions changed since setup. Restore manually.');
      if (!restore) {
        if (existsSync(file)) {
          const backup = file + '.before-browser-kit-' + Date.now() + '.bak';
          copyFileSync(file, backup, constants.COPYFILE_EXCL);
          console.log('Backup:',backup);
        }
        writeFileSync(rollback,JSON.stringify(prior),{mode:0o600});
      }
      const edits = Object.entries(desired).map(([keyPath,value])=>({keyPath,value,mergeStrategy:'replace'}));
      const result = await rpc('config/batchWrite',{edits,expectedVersion:layer.version});
      if (result.status !== 'ok') throw Error('Settings overridden by another configuration layer.');
    }
    const after = await get();
    if (!isDeepStrictEqual(select(user(after).config),desired) ||
        (!restore && !(after.config.approval_policy === 'never' && after.config[key] === full[key]))) throw Error('Codex config read-back mismatch.');
    console.log(restore ? 'PASS restored prior Codex permissions' : 'PASS Codex full access: ' + JSON.stringify(full));
  }
} finally {
  clearTimeout(timer);
  child.stdin.end();
  setTimeout(()=>child.kill(),3000).unref();
}

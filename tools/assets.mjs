import { spawnSync } from 'node:child_process';
import { existsSync, readdirSync, mkdirSync, readFileSync, writeFileSync } from 'node:fs';
import { join, resolve, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';
import { inspectGlb } from './glb.mjs';
import { checkCollisionSpec } from './collision-spec.mjs';
const root = resolve(dirname(fileURLToPath(import.meta.url)), '..');
function probe(cmd,args=['--version']) {const r=spawnSync(cmd,args,{encoding:'utf8',windowsHide:true,timeout:15000});return r.status===0 ? (r.stdout||r.stderr||'OK').trim().split('\n')[0]:null;}
function blender(){const candidates=[process.env.BLENDER,process.env.BLENDER_EXE,'blender'];if(process.platform==='win32'){const base=join(process.env.ProgramFiles||'C:\\Program Files','Blender Foundation');if(existsSync(base))for(const d of readdirSync(base).sort((a,b)=>b.localeCompare(a,undefined,{numeric:true})))candidates.push(join(base,d,'blender.exe'));}if(process.platform==='darwin')candidates.push('/Applications/Blender.app/Contents/MacOS/Blender');return candidates.filter(Boolean).find(x=>probe(x));}
function run(cmd,args){const r=spawnSync(cmd,args,{stdio:'inherit',windowsHide:true,cwd:root});if(r.error)throw r.error;if(r.status!==0)throw Error(cmd+' exited '+(r.status ?? r.signal));}
function assetId(s){if(!s||!/^[a-z0-9][a-z0-9-]{0,63}$/.test(s))throw Error('Asset ID must match lowercase letters, digits and hyphens');return s;}
function pathFor(folder,id,ext){return join(root,'assets',folder,id+ext);}
function need(p){if(!existsSync(p))throw Error('Missing '+p);return p;}
function callBlender(mode,id){const b=blender();if(!b)throw Error('Blender not found. Install Blender and/or set BLENDER to its executable.');const source=pathFor('source',id,'.blend');const spec=need(pathFor('specs',id,'.json'));const args=['--background','--factory-startup','--disable-autoexec'];if(mode!=='generate')args.push(need(source));args.push('--python-exit-code','1','--python',join(root,'tools','blender_asset.py'),'--',mode,spec,root);run(b,args);}
function validate(id){const spec=JSON.parse(readFileSync(pathFor('specs',id,'.json'),'utf8'));const report=inspectGlb(readFileSync(need(pathFor('export',id,'.glb'))),spec);const colIssues=checkCollisionSpec(spec,{collisionGlbExists:existsSync(pathFor('export',id+'-collision','.glb'))});if(colIssues.length){report.issues=[...(report.issues||[]),...colIssues];report.ok=false;}const output=pathFor('reports',id,'.json');mkdirSync(dirname(output),{recursive:true});writeFileSync(output,JSON.stringify(report,null,2)+'\n');console.log(JSON.stringify(report,null,2));if(!report.ok)throw Error('Asset QA failed');}
function main(){const [cmd,id,...rest]=process.argv.slice(2);switch(cmd){case 'doctor':{const b=blender();console.log(JSON.stringify({node:process.version,blender:b?{path:b,version:probe(b)}:null,git:probe('git'),uv:probe('uv'),rojo:probe('rojo'),robloxMcpLauncher:process.platform==='win32'&&process.env.LOCALAPPDATA?existsSync(join(process.env.LOCALAPPDATA,'Roblox','mcp.bat')):process.platform==='darwin'?existsSync('/Applications/RobloxStudio.app/Contents/MacOS/StudioMCP'):null,notes:'Launcher presence does not verify Studio connection.'},null,2));if(!b)process.exitCode=1;break;}
case 'generate':case 'render':case 'export':callBlender(cmd,assetId(id));break;
case 'validate':validate(assetId(id));break;
case 'build':{const a=assetId(id);callBlender('generate',a);callBlender('export',a);validate(a);callBlender('render',a);break;}
case 'prepare':{const a=assetId(id);callBlender('export',a);validate(a);callBlender('render',a);break;}
case 'open':{const b=blender();if(!b)throw Error('Blender missing');run(b,[need(pathFor('source',assetId(id),'.blend'))]);break;}
case 'run':{const b=blender();if(!b)throw Error('Blender missing');run(b,['--background','--factory-startup','--disable-autoexec','--python-exit-code','1','--python',need(resolve(id)), '--',...rest]);break;}
default:console.log('npm run assets -- doctor | generate ID | render ID | export ID | validate ID | build ID | prepare ID | open ID | run SCRIPT [ARGS]\nbuild generates a new source; prepare preserves existing source.');if(cmd&&cmd!=='help')process.exitCode=2;}}
try{main();}catch(e){console.error(e.message);process.exitCode=1;}

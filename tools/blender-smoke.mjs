import {mkdtempSync, mkdirSync, cpSync, rmSync, existsSync, readFileSync} from 'node:fs';
import {tmpdir} from 'node:os';
import {join, dirname, resolve} from 'node:path';
import {fileURLToPath} from 'node:url';
import {spawnSync} from 'node:child_process';
const repo = resolve(dirname(fileURLToPath(import.meta.url)), '..');
const root = mkdtempSync(join(tmpdir(), 'eldoria-blender-'));
try {
  cpSync(join(repo,'tools'),join(root,'tools'),{recursive:true});
  mkdirSync(join(root,'assets','specs'),{recursive:true});
  cpSync(join(repo,'assets','specs','demo-crate.json'),join(root,'assets','specs','demo-crate.json'));
  const r=spawnSync(process.execPath,[join(root,'tools','assets.mjs'),'build','demo-crate'],{cwd:root,stdio:'inherit',windowsHide:true});
  if(r.error) throw r.error;
  if(r.status!==0) throw Error('Blender asset build failed: '+(r.status??r.signal));
  for (const p of ['source/demo-crate.blend','export/demo-crate.glb','reports/demo-crate.json',...['front','side','back','three-quarter'].map(v=>'previews/demo-crate/'+v+'.png')]) {
    const f=join(root,'assets',p);
    if(!existsSync(f)||readFileSync(f).length===0) throw Error('Missing/empty output: '+p);
  }
  if(!JSON.parse(readFileSync(join(root,'assets/reports/demo-crate.json'),'utf8')).ok) throw Error('Validation report failed');
  console.log('Headless Blender generation, GLB export, validator and four renders passed. Studio import not tested.');
} finally {rmSync(root,{recursive:true,force:true});}

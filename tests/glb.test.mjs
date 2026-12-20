import test from 'node:test';import assert from 'node:assert/strict';import {inspectGlb} from '../tools/glb.mjs';
function fixture(g){let s=JSON.stringify(g);s+=' '.repeat((4-s.length%4)%4);const b=Buffer.alloc(20+Buffer.byteLength(s));b.write('glTF');b.writeUInt32LE(2,4);b.writeUInt32LE(b.length,8);b.writeUInt32LE(Buffer.byteLength(s),12);b.write('JSON',16);b.write(s,20);return b;}
const g={accessors:[{count:36}],meshes:[{primitives:[{attributes:{POSITION:0}}]}]};
test('triangle count',()=>assert.equal(inspectGlb(fixture(g)).totalTriangles,12));
test('reject over budget',()=>assert.equal(inspectGlb(fixture(g),{maxTrianglesPerMesh:10}).ok,false));
test('reject empty mesh',()=>assert.equal(inspectGlb(fixture({})).ok,false));
test('reject external textures',()=>assert.equal(inspectGlb(fixture({...g,images:[{uri:'x.png'}]})).ok,false));
test('reject invalid header',()=>assert.throws(()=>inspectGlb(Buffer.from('bad'))));

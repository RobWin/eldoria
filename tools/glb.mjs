export function inspectGlb(buf,spec={}) {
  if(buf.length<20||buf.toString('ascii',0,4)!=='glTF'||buf.readUInt32LE(4)!==2||buf.readUInt32LE(8)!==buf.length)throw Error('Invalid GLB v2 header');
  const len=buf.readUInt32LE(12);if(len%4||20+len>buf.length||buf.toString('ascii',16,20)!=='JSON')throw Error('Invalid GLB JSON chunk');
  const g=JSON.parse(buf.toString('utf8',20,20+len));const limit=spec.maxTrianglesPerMesh??20000;const totalLimit=spec.maxTriangles??50000;const issues=[];let total=0;const meshes=(g.meshes??[]).map((m,i)=>{let triangles=0;for(const p of m.primitives??[]){if((p.mode??4)!==4){issues.push('Mesh '+i+': non-triangle primitive');continue;}const a=g.accessors?.[p.indices??p.attributes?.POSITION];if(!a||!Number.isInteger(a.count)||a.count<3||a.count%3){issues.push('Mesh '+i+': invalid triangle accessor');continue;}triangles+=a.count/3;}if(triangles>limit)issues.push('Mesh '+i+': '+triangles+' exceeds '+limit);total+=triangles;return {name:m.name??String(i),triangles};});
  if(!meshes.length||!total)issues.push('No triangles');if(total>totalLimit)issues.push('Total triangles '+total+' exceeds '+totalLimit);
  for(const image of g.images??[])if(image.uri&&!image.uri.startsWith('data:'))issues.push('External image URI in GLB');
  for(const b of g.buffers??[])if(b.uri&&!b.uri.startsWith('data:'))issues.push('External buffer URI in GLB');
  return {ok:issues.length===0,meshes,totalTriangles:total,materials:g.materials?.length??0,images:g.images?.length??0,bytes:buf.length,issues,scope:'Basic GLB structure and triangle budgets only; Studio import, texture resolution, topology and artistic QA remain separate.'};
}

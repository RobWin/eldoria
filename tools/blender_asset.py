# Executed by Blender's bundled Python, not system Python.
import bpy, json, math, sys
from pathlib import Path
from mathutils import Vector
mode, specfile, root = sys.argv[sys.argv.index('--')+1:]
spec = json.loads(Path(specfile).read_text(encoding='utf-8'))
root = Path(root); aid = spec['id']
if aid != Path(specfile).stem: raise ValueError('Asset ID mismatch')
source = root/'assets/source'/f'{aid}.blend'
export = root/'assets/export'/f'{aid}.glb'
preview = root/'assets/previews'/aid
for path in (source.parent, export.parent, preview): path.mkdir(parents=True, exist_ok=True)
def material(name,color,metallic=0):
    m=bpy.data.materials.new(name);m.diffuse_color=(*color,1);m.use_nodes=True
    p=m.node_tree.nodes.get('Principled BSDF');p.inputs['Base Color'].default_value=(*color,1);p.inputs['Metallic'].default_value=metallic;p.inputs['Roughness'].default_value=.65
    return m
def cube(name,loc,dimensions,mat):
    bpy.ops.mesh.primitive_cube_add(size=1, location=loc);o=bpy.context.object;o.name=name;o.dimensions=dimensions
    bpy.ops.object.transform_apply(location=False,rotation=False,scale=True);o.data.materials.append(mat)
    mod=o.modifiers.new('Edge bevel','BEVEL');mod.width=.025;mod.segments=2
    return o
def generate():
    if source.exists(): raise FileExistsError(f'{source} exists; use prepare or edit a copy instead')
    if aid!='demo-crate': raise ValueError('Add a dedicated generator for new asset IDs; this fixture only supports demo-crate')
    bpy.ops.wm.read_factory_settings(use_empty=True)
    wood=material('Oak',(.27,.12,.045));trim=material('Dark oak',(.11,.045,.02));iron=material('Iron',(.19,.2,.22),.7)
    cube('Body',(0,0,.75),(1.85,1.35,1.36),wood)
    for z in (.12,1.38):
        cube(f'Band-{z}',(0,0,z),(2,1.5,.15),trim)
    for x in (-.91,.91):
        for y in (-.66,.66):
            cube(f'Corner-{x}-{y}',(x,y,.75),(.14,.14,1.5),trim)
    for x in (-.55,0,.55):
        for y in (-.69,.69):cube(f'Brace-{x}-{y}',(x,y,.75),(.065,.08,1.12),iron)
    bpy.ops.wm.save_as_mainfile(filepath=str(source))
def export_asset():
    meshes=[o for o in bpy.context.scene.objects if o.type=='MESH' and not o.hide_render]
    if not meshes: raise ValueError('No exportable meshes')
    bpy.ops.object.select_all(action='DESELECT')
    for o in meshes:o.select_set(True)
    # Include armatures referenced by selected meshes, for future rigged assets.
    for o in meshes:
        for m in o.modifiers:
            if m.type=='ARMATURE' and m.object:m.object.select_set(True)
    bpy.ops.export_scene.gltf(filepath=str(export),export_format='GLB',use_selection=True,export_apply=True)
def render():
    scene=bpy.context.scene
    pts=[o.matrix_world@Vector(v) for o in scene.objects if o.type=='MESH' for v in o.bound_box]
    if not pts:raise ValueError('No mesh bounds')
    lo=Vector(tuple(min(v[i] for v in pts) for i in range(3)));hi=Vector(tuple(max(v[i] for v in pts) for i in range(3)));center=(lo+hi)/2;size=max((hi-lo).length,.1)
    scene.render.engine='CYCLES';scene.cycles.samples=16;scene.cycles.device='CPU';scene.render.resolution_x=640;scene.render.resolution_y=640;scene.render.resolution_percentage=100;scene.render.image_settings.file_format='PNG';scene.render.film_transparent=False
    world=bpy.data.worlds.new('Preview world');scene.world=world;world.use_nodes=True;world.node_tree.nodes['Background'].inputs[0].default_value=(.15,.15,.15,1);world.node_tree.nodes['Background'].inputs[1].default_value=.7
    for name,direction,power in [('Key',(3,-4,5),700),('Fill',(-4,-2,3),350),('Rim',(1,4,4),500)]:
        data=bpy.data.lights.new(name,'AREA');data.energy=power*size**2/9;data.shape='DISK';data.size=size;obj=bpy.data.objects.new(name,data);scene.collection.objects.link(obj);obj.location=center+Vector(direction)*size/3;obj.rotation_euler=(center-obj.location).to_track_quat('-Z','Y').to_euler()
    cam=bpy.data.objects.new('QA camera',bpy.data.cameras.new('QA camera'));scene.collection.objects.link(cam);scene.camera=cam;cam.data.type='ORTHO';cam.data.ortho_scale=size*1.25;cam.data.clip_end=max(cam.data.clip_end,size*4)
    for name,vec in [('front',(0,-1,0)),('side',(1,0,0)),('back',(0,1,0)),('three-quarter',(1,-1,.7))]:
        cam.location=center+Vector(vec).normalized()*size*2;cam.rotation_euler=(center-cam.location).to_track_quat('-Z','Y').to_euler();scene.render.filepath=str(preview/f'{name}.png');bpy.ops.render.render(write_still=True)
if mode=='generate':generate()
elif mode=='export':export_asset()
elif mode=='render':render()
else:raise ValueError(mode)

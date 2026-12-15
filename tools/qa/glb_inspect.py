# Read a GLB without Blender: world positions of named nodes at the first animation key (glTF is Y-up).
import json, struct, sys
def load(p):
    b = open(p, 'rb').read(); n = struct.unpack_from('<I', b, 12)[0]
    j = json.loads(b[20:20+n]); bin_ = b[20+n+8:]
    return j, bin_
def acc(j, bin_, i):
    a = j['accessors'][i]; v = j['bufferViews'][a['bufferView']]
    k = {'SCALAR':1,'VEC3':3,'VEC4':4}[a['type']]; off = v.get('byteOffset',0) + a.get('byteOffset',0)
    f = struct.unpack_from('<%df' % (a['count']*k), bin_, off)
    return [f[i*k:(i+1)*k] for i in range(a['count'])]
def qmul(a,b):
    x1,y1,z1,w1=a; x2,y2,z2,w2=b
    return (w1*x2+x1*w2+y1*z2-z1*y2, w1*y2-x1*z2+y1*w2+z1*x2, w1*z2+x1*y2-y1*x2+z1*w2, w1*w2-x1*x2-y1*y2-z1*z2)
def qrot(q,v):
    x,y,z,w=q; p=(v[0],v[1],v[2],0); r=qmul(qmul(q,p),(-x,-y,-z,w)); return r[:3]
j, bin_ = load(sys.argv[1])
nodes = j['nodes']; T = {i: list(n.get('translation',[0,0,0])) for i,n in enumerate(nodes)}; R = {i: list(n.get('rotation',[0,0,0,1])) for i,n in enumerate(nodes)}
for ch in j['animations'][0]['channels']:
    s = j['animations'][0]['samplers'][ch['sampler']]; vals = acc(j, bin_, s['output']); t = ch['target']
    if t['path'] == 'translation': T[t['node']] = list(vals[0])
    if t['path'] == 'rotation': R[t['node']] = list(vals[0])
parent = {c:i for i,n in enumerate(nodes) for c in n.get('children',[])}
def world(i):
    if i not in parent: return T[i], R[i]
    pt, pr = world(parent[i]); return [a+b for a,b in zip(pt, qrot(pr, T[i]))], qmul(pr, R[i])
roots = [i for i in range(len(nodes)) if i not in parent]
print("scene roots:", [(nodes[i].get('name'), nodes[i].get('rotation'), nodes[i].get('translation')) for i in roots])
print("animations:", [a.get('name') for a in j['animations']], "| meshes:", len(j.get('meshes',[])), "| materials:", len(j.get('materials',[])))
for name in sys.argv[2:]:
    i = next(k for k,n in enumerate(nodes) if n.get('name') == name)
    print(name, "world (Y-up):", tuple(round(c,3) for c in world(i)[0]))

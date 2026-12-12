"""Generate lightweight, painted meshes from the original sculpt controls."""
from scipy.interpolate import CubicSpline
from scipy import ndimage as ndi
from skimage.measure import marching_cubes
from math import *
import time
import numpy as np, trimesh as tm, ctypes as ct
from scipy.spatial.transform import Rotation
from scipy.sparse import coo_matrix
from pathlib import Path
import fast_simplification as fs
def rot(*a):return Rotation.from_euler('xyz',a,degrees=True).as_matrix()
def s(x,a,b):
 t=np.clip((x-a)/(b-a),0,1);return t*t*(3-2*t)
def gauss(*v):return np.exp(-sum(t*t for t in v))
ROOT=Path(__file__).resolve().parent.parent
start=time.time()
pose="A"
step=.4
def log(*a):print(round(time.time()-start,1),*a,flush=True)
class V(ct.Structure):
 _fields_=[(i,ct.c_float) for i in "xyz"]
lib=ct.CDLL(str(ROOT/'Build/sculpt.dylib'))
f=ct.c_float
def field(low, high, spacing):
 global D,M,o,step,X,Y,Z,R,O
 step=spacing
 o=np.array(low,float)
 X,Y,Z=np.ceil((np.array(high)-o)/step).astype(int)
 D=np.full((Z,Y,X),16,np.float32)
 M=np.zeros_like(D,dtype=np.uint8)
 R,O=np.eye(3),np.zeros(3)
 lib.init(ct.c_void_p(D.ctypes.data),ct.c_void_p(M.ctypes.data),int(X),int(Y),int(Z),f(step),V(*o))
def unit(a):return np.array(a)/np.linalg.norm(a)
def basis(axis,up=(0,0,1)):
 a=unit(axis);b=unit(np.cross(up,a));return np.column_stack((a,b,np.cross(a,b)))
R=np.eye(3);O=np.zeros(3)
def E(p,r,k=1,m=1,ang=(0,0,0),power=2):
 A=R@(rot(*ang) if np.shape(ang)==(3,) else ang)
 lib.oval(V(*(O+R@p)),V(*r),*[V(*a) for a in A.T],f(k),m,f(power))
def L(a,b,r,s=None,k=.1,m=1):
 lib.stroke(V(*(O+R@a)),V(*(O+R@b)),f(r),f(r if s is None else s),f(k),m)
def path(pts,k=.16,m=0,res=4):
 p=np.array(pts,float)
 q=CubicSpline(np.arange(len(p)),p,bc_type='natural')(np.linspace(0,len(p)-1,(len(p)-1)*res+1))
 for a,b in zip(q,q[1:]):L(a[:3],b[:3],a[3],b[3],k,m)
def bulb(a,b,w,d,k,m=1):
 a,b=np.array(a),np.array(b)
 E((a+b)*.5,[np.linalg.norm(a-b)*.5,w,d],k,m,basis(b-a))
def trunk():
 # rump, long slope of back, thick mantle, abdomen
 E((0,-7,31),(44,38,38),5)
 E((0,-8,57),(40,35.6,42),11)
 E((0,3,68),(44,30,28),9)
 E((0,10,44),(39,32,36),8,2,(-11,0,0))
 E((1,15,34),(37,30,24),6,2)
 E((0,4,82),(31,28,26),8)
 # left residual upper arm
 E((36,8,61),(15.5,18,26),6,1,(20,12,-6))
 E((40,19,50),(12.4,14,16),4.5,1,(16,-9,0))

for file in ('portrait','millinery','fur','accessories'):
 exec((ROOT/'Source'/'Sculpt'/(file+'.py')).read_text())

def surface(count):
 ndi.gaussian_filter(D,.61,output=D,mode='nearest',truncate=2.6)
 v,t,_,_=marching_cubes(D,0,allow_degenerate=False)
 v=np.ascontiguousarray(v[:,::-1]*step+o)
 v,t=fs.simplify(v,t,target_count=count,agg=5)
 mesh=tm.Trimesh(v,t,process=False)
 if mesh.volume<0: mesh.invert()
 return mesh
def save(name,data,idx):
 assert np.isfinite(data).all() and idx.max()<len(data)
 with open(ROOT/'assets'/(name+'.mesh'),'wb') as file:
  file.write(np.array([len(data),idx.size],dtype='uint32').tobytes())
  file.write(data.astype('<f4').tobytes())
  file.write(idx.astype('<u4').tobytes())
 log(name,len(data),idx.size//3)
def paint(hat,bare=False):
 global H,A,pose
 pose='B' if hat else 'A'
 name='Hat-and-orange' if hat else 'Blossom'
 H,A=(np.array([2,15,88]),rot(-10,4,-3)) if hat else (np.array([0,14,92]),rot(-1,-3,5))
 field([-58,-52,-5],[59,59,136],.365)
 trunk()
 face()
 groom()
 if not bare: props()
 np.maximum(D,(-o[2]-np.arange(Z,dtype='f')*step)[:,None,None],out=D)
 mesh=surface(100000)
 p=np.ascontiguousarray(mesh.vertices,'f')
 n=np.ascontiguousarray(mesh.vertex_normals,'f')
 f=np.ascontiguousarray(mesh.faces,'int32')
 assert np.linalg.norm(p-[0,0,60],axis=1).max()<90
 ao=np.zeros(len(p),'f')
 lib=ct.CDLL(str(ROOT/'Build/occlusion.dylib'))
 lib.bake(len(p),len(f),*[ct.c_void_p(arr.ctypes.data) for arr in [p,n,f,ao]])
 i,j=f.ravel(),np.roll(f,1,1).ravel()
 g=coo_matrix((np.ones(len(i)),(i,j)),shape=(len(p),)*2).tocsr()
 def blur(a): return (g@a)/np.asarray(g.sum(axis=1)).ravel()
 ao=.5*ao+.5*blur(ao)
 x,y,z=p.T
 q=(p-H)@A
 a,b,c=q.T;u=abs(a)
 color=np.zeros_like(p)
 def put(rgb,w=1):
  color[:]+=np.expand_dims(np.clip(w,0,1),-1)*(np.asarray(rgb)/255-color)
 put([87,73,68])
 put([120,94,77],.72*gauss(x/46,(z-82)/32))
 put([181,139,107],s(z,40,20)*s(y,-3,28))
 put([234,196,160],s(y,15,38)*s(abs(x),41,26)*s(z,11,28)*s(z,85,69))
 put([255,226,194],.7*gauss(x/21,(z-52)/24)*s(y,30,39))

 put([106,87,75],s(z,72,97))
 head=s(c,-30,-15)*s(b,-8,12)*s(u,36,29)
 put([163,135,111],head)
 put([207,182,155],head*s(b,10,26)*s(c,-14,12))
 put([137,113,99],head*s(c,14,25))
 put([85,69,65],head*s(c,-5,-22)*s(u,24,10))
 put([74,58,56],head*gauss(u/20,(c-4)/8)*s(b,11,23))
 put([194,176,160],head*gauss((u-15)/9,(c+8)/8)*s(b,18,29))
 put([76,57,51],s(b,20,27)*gauss(u/13,(c+17)/4.3))
 put([232,206,173],head*s(b,16,28)*gauss((c-14+.024*a*a)/4.6))
 skin=s(b,18,24)*s(c,14,9)*s(c,-18,-15)*s(u,10+6*gauss((c-5)/6),5+5*gauss((c-5)/6))
 put([167,94,87],skin)
 put([225,150,129],skin*s(b,26,36))
 put([207,117,112],skin*gauss((c-9)/4))
 put([98,52,48],skin*gauss((u-6.3)/4.7,(c-4.9)/3.7))
 put([69,35,33],gauss((u-2.03)/1.17,(c+9.62+.52*(1.9-u))/.7)*s(b,35,37))
 put([90,45,43],gauss((c+16.2)/.62,u/9)*s(b,30,34))
 weight=s(c,-31,-10)*s(u,37,29)*s(b,-16,10)
 if hat:
  hx,hy,hz=((q-[1,7,24.6])@rot(-1,-6,-6)).T
  hr=np.hypot(hx,hy)
  cap=s(hr,25.9,24)*s(hz,-2.36,-.9)*s(hz,4,2)+s(hr,18.3,15.75)*s(hz,1,4)
  put([238,192,121],cap)
  put([144,113,73],cap*s(hz,1.7,4.2)*s(hz,10,7.6))
  ang=(np.arctan2(-hx,hy)-np.deg2rad(7)+np.pi/11)%(np.pi*2/11)-np.pi/11
  daisy=np.hypot(hr*np.sin(ang),hz-6.12)
  petal=s(hr,16.3,17.04)*s(daisy,4.24,3.8)*s(hz,1.91,2.8)
  put([255,250,231],petal)
  put([255,170,15],petal*s(daisy,1.7,1))
  weight=np.maximum(weight,np.clip(cap+petal,0,1))
 elif not bare:
  fx,fy,fz=((q-[-13.1,23.75,26.25])@rot(-54,-24,8)).T
  r=np.hypot(fx,fy)
  flower=s(r,9.33,8.35)*s(fz,-2.75,-.6)
  put([255,248,231],flower)
  put([255,177,23],flower*s(r,3.1,2.25)*s(fz,1,2.7))
 weight=.3*weight+.7*blur(blur(weight))
 weight[(b>22)&(u<12)&(c>-18)&(c<12)]=1
 # vertex layout, four packed float4 attributes
 data=np.c_[p,weight,n,ao,color,np.full(len(p),float(hat)),q,np.zeros(len(p))].astype('f')
 save("Bare" if bare else name,data,f)

def limbs():
 # Rest axes point down the shaft (-Z). The wrist and ankle frames have
 # fingers/toes along +Y and the back of the hand or foot facing +Z.
 global pose,O
 pose='A'
 blocks=[];triangles=[]
 def add(mesh,bone,c1,c2,blend):
  v,n=mesh.vertices.copy(),mesh.vertex_normals.copy()
  t=mesh.faces.copy()
  if bone in (7,8,9):
   v[:,0]*=-1;n[:,0]*=-1;t=t[:,::-1]
  color=(np.array(c1)+(np.array(c2)-c1)*blend[:,None])/255
  ao=np.clip(.93+.12*n[:,1]-.14*abs(n[:,2]),.4,1)
  triangles.append(t+sum(map(len,blocks)))
  blocks.append(np.c_[v,np.zeros(len(v)),n,ao,color,np.zeros((len(v),4)),np.full(len(v),bone)])
 for bone,length,r0,rm,r1,c1,c2 in [
   (1,35,16.9,17.4,14.4,[107,87,76],[71,61,60]),
   (2,37,14.6,14.6,8.2,[72,62,60],[88,70,65]),
   (4,31,20,19.5,15,[90,73,65],[156,119,98]),
   (5,32,14.9,13,8.8,[156,119,98],[110,85,75])]:
  field([-27,-27,4],[27,27,90],.45)
  O=np.array([0,0,65])
  L([0,0,0],[0,0,-length*.44],r0,rm,2)
  L([0,0,-length*.44],[0,0,-length],rm,r1,3)
  groom()
  mesh=surface(11200)
  mesh.apply_translation([0,0,-65])
  w=s(-mesh.vertices[:,2],-4,length+1)
  add(mesh,bone,c1,c2,w)
  if bone>=4:add(mesh,bone+3,c1,c2,w)
 for bone in (3,6):
  hand=bone==3
  field([-17,-13,-12],[17,32,12],.235)
  E([0,2,0],[7.6,8,5.25],2,0)
  E([0,8,-.4],[8.2,7.8,4.45],1.9,0)
  for j in range(4):
   x=(j-1.5)*3.95
   tip=(21,24,24.5,22.4)[j] if hand else (19,21,21.5,20.5)[j]
   path([(x*.8,8,0,2.3),(x,13.4,0,2.06),(x*1.14,tip-4,-.92,1.81),(x*1.17,tip-1.6,-2.61,1.63),(x*1.14,tip,-3.75,1.53)],.31)
   E([x*1.17,tip-1,-1.92],[1.24,1.52,.62],.14,0,(-42,0,0))
  path([(4.7,3,0,3.8),(8.2,6,-.6,2.9),(10.7,10,-1.6,2.21),(11.5,14,-3.4,1.93)],.6)
  mesh=surface(10400)
  w=s(mesh.vertices[:,1],-2,21)
  add(mesh,bone,[86,65,60],[146,98,90],w)
  if not hand:add(mesh,9,[86,65,60],[146,98,90],w)
 field([-16,-16,-16],[16,16,16],.35)
 E((0,0,0),(13.7,12.2,11.9),.48,0,(4,8,-5))
 E((0,12.2,2),(1.4,1.15,1.24),.5,-1)
 mesh=surface(4250)
 add(mesh,10,[225,118,9],[255,172,18],s(mesh.vertices[:,2],-10,6))
 save('Limbs',np.vstack(blocks),np.vstack(triangles))

if __name__=='__main__':
 for hat in [False,True]:paint(hat)
 paint(False,True)
 accessories()
 limbs()

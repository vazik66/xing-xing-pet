def groom():
 rng=np.random.default_rng(413)
 def un(v):return v/np.maximum(np.linalg.norm(v,axis=1,keepdims=True),.00001)
 def clip(v):return np.clip(v,0,1)
 pts=[];normals=[];ids=[]
 for iz in range(2,Z-3,18):
  d=D[iz:min(iz+18,Z-3)]
  z,y,x=np.where((abs(d)<step*.75)&(M[iz:iz+len(d)]>0))
  z+=iz
  idx=rng.random(len(x))<step*step*1.52
  x,y,z=x[idx],y[idx],z[idx]
  n=un(np.column_stack([D[z,y,x+1]-D[z,y,x-1],D[z,y+1,x]-D[z,y-1,x],D[z+1,y,x]-D[z-1,y,x]]))
  pts.append(o+np.column_stack([x,y,z])*step-n*D[z,y,x,None])
  normals.append(n)
  ids.append(M[z,y,x])
 p=np.vstack(pts);n=np.vstack(normals);tags=np.hstack(ids)
 x,y,z=p.T
 s=np.tanh(x/6)
 dx=.23*s
 dy=-.14+np.zeros_like(x)
 dz=-np.ones_like(x)
 leg=clip((31-z)/15)*clip((y-10)/11)
 dx=dx*(1-leg)-s*leg
 dy+=.5*leg
 dz+=.67*leg
 armzone=clip((-x-20)/9)*clip((y-27)/10)
 if pose=='A':
  dx+=armzone*.61;dy+=armzone*.69
 elif pose=='B':
  armzone=np.maximum(armzone,clip((z-83)/9)*clip((y-41)/4)*clip((-x-9)/7))
  dx+=armzone*.65;dy+=armzone*.3;dz+=armzone*2.15
 else:
  dx+=armzone*.94;dy+=armzone*.34;dz+=armzone*1.79
 vec=np.column_stack([dx,dy,dz])
 q=(p-H)@A
 a,b,c=q.T
 s=np.tanh(a*.72+.3*np.sin(c))
 brow=clip((c-4)/6)*clip((b-8)/9)
 crown=clip((c-14)/9)
 cheek=clip((b-14)/8)*clip((4-c)/5)*clip((c+21)/8)
 whisker=clip((b-23)/6)*clip((-c+2)/6)
 hx=s*(.22+.95*brow+.46*crown+cheek*.85)
 hy=-.28-.65*crown+1.35*brow-.12*cheek
 hz=-1+.6*crown+whisker*.93+.47*brow
 head=tags==3
 vec[head]=(np.column_stack([hx,hy,hz])@A.T)[head]
 vec=un(vec)
 wave=np.column_stack([np.sin(.48*z+.28*x+.09*y),np.sin(.37*x+.09*y+.4*z),np.cos(.39*x+.29*y-.32*z)])
 vec+=wave*.113+rng.normal(0,.033,p.shape)
 vec=un(vec-n*(n*vec).sum(1,keepdims=True))
 side=np.cross(n,vec)
 # An anisotropic displacement in the underlying surface. No tubes, tips or separate hairs.
 coat=np.where(head,1.08,np.where(tags==2,.61,.88))
 coat*=np.where((z<11)|((x<-11)&(y>43)),.78,1)
 coat*=np.where(head&(b>20)&(c>6)&(c<13),.8,1)
 coat*=np.where(head&(b>25)&(c<0),.78,1)
 coat*=np.where(head&(abs(a)<4)&(b>23)&(c<14),.66,1)
 keep=rng.random(len(p))<.235
 locations=p[keep].astype('f')
 ax=vec[keep].astype('f')
 cs=(side[keep]*rng.uniform(3.43,5.93,(len(ax),1))).astype('f')
 phi=rng.uniform(-pi,pi,len(ax)).astype('f')
 amp=coat[keep].astype('f')
 lib.etch(len(ax),*[ct.c_void_p(i.ctypes.data) for i in (locations,cs,ax,phi,amp)])
 log('coat relief')

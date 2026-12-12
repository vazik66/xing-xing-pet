def flower(p,size,orientation,n):
 global R,O
 temp=R,O
 O=O+R@p; R=R@orientation
 # Filled corolla at the back. Petal relief grows directly from an inset boss.
 E((0,0,-.24*size),(size*.87,size*.87,size*.309),size*.085,0)
 E((0,0,-.38*size),(size*.75,size*.75,size*.39),size*.145,0)
 for i in range(n):
  t=360*i/n+(1.6*sin(i*1.6))
  E(rot(0,0,t)@[size*.54,0,-.024*size],(size*(.55+.02*sin(i*3)),size*(.34 if n==5 else .189),size*.211),size*.055,0,(0,(-9 if i%2 else -4),t))
  if n==8:
   E(rot(0,0,t)@[size*.56,0,-.24*size],(size*.52,size*.182,size*.29),.23,0,(0,-3,t))
  if n==5:
   path0=[(*((rot(0,0,t)@[size*r,0,size*(.202 if i%2 else .171)])),w) for r,w in [(.29,.29),(.56,.39),(.93,.22)]]
   path(path0,.09,-1)
 E((0,0,.18*size),(size*.34,size*.34,size*.225),size*.07,0)
 if size>5:
  for i in range(11):
   t=i*2*pi/11
   E((size*.237*cos(t),size*.237*sin(t),size*.321),(.67,.67,.67),.15,0)
  for i in range(5):
   t=i*2*pi/5
   E((size*.106*cos(t),size*.106*sin(t),size*.377),(.61,.61,.66),.15,0)
 R,O=temp
def props():
 global R,O
 R,O=A,H
 if pose=='A':
  flower([-13.1,23.75,26.25],8.4,rot(-54,-24,8),5)
 if pose=='B':
  O=H+A@[1,7,24.6];R=A@rot(-1,-6,-6)
  E([0,0,0],(24.4,23.25,2.38),1,0,power=-2.75)
  E([0,0,4],(15.7,15.7,13.8),1.2,0,power=-2.42)
  # Woven bands track the crown in equal arcs from apex to the rolled edge.
  t=np.linspace(0,pi/2,360)
  r=15.7*np.sin(t)**(2/2.42);z=4+13.8*np.cos(t)**(2/2.42)
  lens=np.r_[0,np.cumsum(np.hypot(np.diff(r),np.diff(z)))]
  for i,dist in enumerate(np.arange(1.0,lens[-1]+.01,1.39)):
   x=np.interp(dist,lens,r); y=np.interp(dist,lens,z)
   ring(x,x,y,.61,i)
  for i in range(6):
   xr=24.14-i*1.46
   zr=2.38*(1-(xr/24.4)**2.75)**(1/2.75)
   ring(xr,xr*23.25/24.4,zr,.63,i)
  ring(23.94,22.82,0,.99,0)
  # Broad ribbon beneath the daisies
  E((0,0,5.25),(16.57,16.57,4.24),.38,0,power=-3.45)
  for i in range(11):
   t=360*i/11+7
   flower(rot(0,0,t)@[0,16.95,6.12],3.86,rot(0,0,t)@rot(-84,0,0),8)
 R,O=np.eye(3),np.zeros(3)
def ring(a,b,z,r,i):
 count=max(32,int(a*10))
 pts=[(a*cos(t),b*sin(t),z) for t in np.linspace(0,2*pi,count+1)]
 for j,(p,q) in enumerate(zip(pts,pts[1:])):
  u=r+.084*sin((j+i)*pi*.5);v=r+.084*sin((j+i+1)*pi*.5)
  L(p,q,u,v,.06,0)

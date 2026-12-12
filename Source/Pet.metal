#include <metal_stdlib>
using namespace metal;
struct Point {float4 body, normal, tint, face;};
struct Pose {
 float4 head; // turn, lift, tilt, eyelid closure
 float4 body; // breath, bounce, sway, meal
 float4 gaze; // pupils, chewing, hat
 float4 expression; // yawn, affection, stretch, landing
 float4 visitor; // position in the view plane, roll, size
 float4 detail; // wing angle, bank, fruit, gesture rhythm
 float4 action; // arm lift and swing, right and left foot extensions
 float4 gear; // headwear, hand item, lap orange, grip
 float4 idle; // lap, grooming, looking at hand, belly rub
 float4 ball; // view x, height, spin, visible scale
 float4 catchHand; // reach x, height, squash, delight
 float4 social; // palm recoil, tickle, delight, hug
 float4 snarl; // upper lip, jaw, brow, asymmetric sneer
 float4 walk; // stance blend, stride cycle, heading, travel
};
struct Pixel {
 float4 position [[position]];
 float3 normal; float4 color; float3 face; float3 world;
};
float2 spin(float2 v,float a){
 return float2(v.x*cos(a)-v.y*sin(a),v.x*sin(a)+v.y*cos(a));
}
float3 turn(float3 v,float3 a){
 v.yz=spin(v.yz,a.y);
 v.xz=spin(v.xz,a.z);
 v.xy=spin(v.xy,-a.x);
 return v;
}
float4 project(float3 p){
 return float4((p.x+1.6f)*(2.f/FRAME_SPAN),(p.z-.078f*p.y-64.f)*(2.f/FRAME_SPAN),.5f-(p.y+.078f*p.z)/240.f,1.f);
}
float3 movePoint(float3 p, float w, constant Pose& pose) {
 float hat=pose.gaze.w;
 float3 pivot=float3(2*hat,11,81-3*hat);
 float breath=pose.body.x*smoothstep(12.f,48.f,p.z);
 float reach=pose.expression.z, land=pose.expression.w;
 p.y+=breath*1.1f*(1-w)*smoothstep(5.f,34.f,p.y);
 p.x+=p.x*(.014f*breath + .055f*land - .029f*reach)*(1-w)*smoothstep(3.f,37.f,p.z);
 p.z+=breath + (4.1f*reach - 3.8f*land)*smoothstep(15.f,80.f,p.z);
 p=mix(p,turn(p-pivot,pose.head.xyz)+pivot,w);

 return p;
}
float3 scene(float3 p,constant Pose& pose) {
 float up=pose.walk.x;
 p.y-=26*up;
 p.xy=spin(p.xy,-1.22f*pose.walk.z*up);
 p.xz=spin(p.xz,pose.body.z);
 p.z+=pose.body.y;
 return p*(1-.17f*up);
}
float jawShift(float3 q,constant Pose& pose) {
 float jaw=smoothstep(21.f,32.f,q.y)*(1-smoothstep(7.f,15.f,abs(q.x)))
          *smoothstep(-28.f,-20.f,q.z)*(1-smoothstep(-17.7f,-14.5f,q.z));
 float shift=-jaw*(4.6f*pose.expression.x+1.6f*pose.gaze.z);
 shift+=1.2f*pose.expression.y*smoothstep(4.f,9.f,abs(q.x))*(1-smoothstep(9.f,14.f,abs(q.x)))
      *(1-smoothstep(1.f,6.f,abs(q.z+16)))*smoothstep(24.f,32.f,q.y);
 return shift;
}
float contact(float3 p,constant float4x4* bones) {
  float ao=1;
  // Approximate contact shadows from the moving limbs on the coat.
  float3 point=(bones[0]*float4(p,1)).xyz;
  for(int j=1;j<=8;j++){
   if(j==3||j==6) continue;
   float3 a=bones[j][3].xyz,b=bones[j+1][3].xyz;
   float f=saturate(dot(point-a,b-a)/max(.1f,dot(b-a,b-a)));
   float r=j==1?16.f:(j==2?mix(14.f,8.f,f):(j==4||j==7?18.f:mix(15.f,9.f,f)));
   float d=distance(point,mix(a,b,f))-r;
   ao*=mix(.48f,1.f,smoothstep(-1.f,9.f,d));
  }
  return ao;
}
float limbShade(float3 p,float up) {
  float d=length((p-float3(0,12*up,43+14*up))/float3(43,38,43));
  return mix(.48f,1.f,smoothstep(.83f,1.24f,d));
}
// Deform the surface and its roots with the same joint, jaw, neck and
// digit transforms. The surface pass has no sweep and drops that work.
void deform(thread float3& p,thread float3& n,thread float3& sweep,thread float& ao,
            float3 q,int part,float w,constant Pose& pose,constant float4x4* bones) {
 float up=pose.walk.x;
 if(part==0){
  // Keep the entire lip on the skull. A step in neck weights across the
  // lower lip would pull a triangle over the incisors during a turn.
  w=max(w,smoothstep(12.f,23.f,q.y)*smoothstep(-29.f,-21.f,q.z)*(1-smoothstep(12.f,23.f,abs(q.x))));
  p.z+=jawShift(q,pose);
  if(pose.snarl.z>0 || pose.snarl.x>0) {
   float x=abs(q.x), z=q.z;
   float front=smoothstep(17.f,27.f,q.y);
   float lift=pose.snarl.x*front;
   float cheek=smoothstep(2.f,9.f,x)*(1-smoothstep(10.f,21.f,x))*(1-smoothstep(2.f,11.f,abs(z+10)));
   float mouth=(1-smoothstep(6.f,14.f,x))*(1-smoothstep(4.f,10.f,abs(z+16)));
   float upper=smoothstep(-17.f,-14.5f,z);
   p.z+=mouth*(upper*.91f*lift-(1-upper)*1.03f*front*pose.snarl.y);
   p.z+=cheek*(1.28f*lift+.4f*pose.snarl.w*sign(q.x));
   p.x+=sign(q.x)*cheek*lift*.65f;
   p.y-=cheek*lift*1.06f;
   p.z-=front*pose.snarl.z*(1-smoothstep(2.f,11.f,x))*(1-smoothstep(1.f,6.f,abs(z-10.f)))*1.13f;
  }
  p=movePoint(p,w,pose);
  n=mix(n,turn(n,pose.head.xyz),w);
  sweep=mix(sweep,turn(sweep,pose.head.xyz),w);

  ao*=contact(p,bones);
  // Counter-rotate the neck as she leans onto her supporting hand.
  float3 neck=float3(0,11,81-3*pose.gaze.w);
  p.yz=neck.yz+spin(p.yz-neck.yz,.74f*up*w);
  n.yz=spin(n.yz,.74f*up*w);
  sweep.yz=spin(sweep.yz,.74f*up*w);
 } else {
  if(part==10 && pose.gear.z<.5f) p=float3(0);
  if(part==11) p*=smoothstep(.05f,.82f,pose.gear.w);
  if(part==3){
   float t=pose.body.w;
   float grip=smoothstep(.15f,.34f,t)*(1-smoothstep(.8f,1.02f,t));
   float curl=max(.88f*grip,(pose.gear.y==1 ? .99f:1.35f)*pose.gear.w);
   curl=max(curl,pose.ball.w*.68f);
   curl=max(curl,.46f*pose.idle.y+.4f*pose.idle.z+.21f*pose.idle.x)*(1-up);
   float a=-curl*smoothstep(8.f,23.f,p.y);
   p.yz=float2(10,0)+spin(p.yz-float2(10,0),a);
   n.yz=spin(n.yz,a);
   sweep.yz=spin(sweep.yz,a);
  }
  if(part==6||part==9){
   float a=pose.gear.z*(1-up)*smoothstep(7.f,21.f,p.y)*.65f;
   p.yz=float2(9,0)+spin(p.yz-float2(9,0),-a);
   n.yz=spin(n.yz,-a);
   sweep.yz=spin(sweep.yz,-a);
  }
 }
 p=(bones[part]*float4(p,1)).xyz;
 n=(bones[part]*float4(n,0)).xyz;
 sweep=(bones[part]*float4(sweep,0)).xyz;
 if(part>0 && part<10){
  // Darken the fur where limbs turn back under the belly and shoulder.
  ao*=limbShade(p,up);
 }
}
vertex Pixel sculpture(uint index [[vertex_id]],device const Point* points [[buffer(0)]],
                       constant Pose& pose [[buffer(1)]],constant float4x4* bones [[buffer(2)]]){
 Point v=points[index]; float3 p=v.body.xyz, n=v.normal.xyz,q=v.face.xyz;
 int part=int(v.face.w);
 float up=pose.walk.x, w=v.body.w;
 float3 tint=v.tint.rgb;
 float ao=v.normal.w;
 float3 sweep=float3(0);
 deform(p,n,sweep,ao,q,part,w,pose,bones);
 p=scene(p,pose);
 n.xy=spin(n.xy,-1.22f*pose.walk.z*up);
 n.xz=spin(n.xz,pose.body.z);
 Pixel result={project(p),n,float4(tint,ao),q,v.body.xyz};
 return result;
}
float hash(float3 p){
 p=fract(p*.1031f);p+=dot(p,p.yzx+33.33f);return fract((p.x+p.y)*p.z);
}
fragment float4 paint(Pixel i [[stage_in]],constant Pose& pose [[buffer(1)]]){
 float3 n=normalize(i.normal), base=i.color.rgb;
 if(i.face.z>490) {
  float3 local=normalize(i.world);
  float sector=(atan2(local.y,local.x)+M_PI_F)*3/M_PI_F;
  int panel=int(sector)%3;
  float3 dye=panel==0?float3(1,.18f,.18f):(panel==1?float3(1,.75f,.08f):float3(.02f,.72f,.81f));
  float seam=min(fract(sector),1-fract(sector));
  float trim=max(1-smoothstep(.03f,.065f,seam),smoothstep(.88f,.92f,abs(local.z)));
  dye=mix(dye,float3(1,.97f,.86f),trim);
  float lit=saturate(dot(n,normalize(float3(-.5f,.69f,.7f))));
  float shine=pow(saturate(dot(n,normalize(float3(-.35f,.86f,.49f)))),72.f);
  return float4(saturate(dye*(.58f+.54f*lit)+shine*.73f),1);
 }
 float3 key=normalize(float3(-.44f,.72f,.68f));
 float3 view=normalize(float3(0,1,.078f));
 float diffuse=saturate(dot(n,key)*.75f+.25f);
 float rim=pow(1-saturate(dot(n,view)),2.3f)*saturate(n.z+.45f);
 float ao=saturate(i.color.a);
 float3 light=float3(.59f,.61f,.66f)+diffuse*float3(.59f,.54f,.47f);
 float3 color=base*light*(.43f+.59f*sqrt(ao));
 color+=rim*float3(.29f,.25f,.19f)*ao;
 color+=.019f*(hash(floor(i.world*2.7f))-.5f);
 float3 q=i.face;
 float x=abs(q.x), z=q.z;
 if(q.y>22 && x<16 && abs(z)<18) {
  // Soften the skin-to-coat transition around the nose and the eye sockets.
  float muzzle=smoothstep(25.f,34.f,q.y)*(1-smoothstep(3.f,10.f,x));
  float bridge=smoothstep(-10.f,0.f,z);
  float mask=length(float2((x-6.5f)/6.f,(z-5.f)/5.f));
  float surround=1-smoothstep(.72f,1.37f,mask);
  float snout=smoothstep(23.f,32.f,q.y)*(1-smoothstep(6.f,10.f,x))*smoothstep(-18.f,-14.f,z);
  float grey=smoothstep(-9.f,-2.f,z)*(1-smoothstep(0.f,4.f,z));
  color*=1-.08f*surround-.19f*muzzle*bridge;
  float greyValue=dot(color,float3(.31f,.53f,.16f));
  color=mix(color,greyValue*float3(1.05f,.95f,.97f),snout*(.29f+.44f*grey));
  color*=1-.18f*grey*snout;
  float pores=hash(floor(i.world*2.35f));
  color+=snout*(.076f*(pores-.5f)-.091f*step(.91f,pores)*smoothstep(1.f,4.f,x));
  // Shallow crescents below the lower lids and the paired bridge creases.
  float scrunch=abs(z-1.51f+.13f*x+.13f*cos(2.f*x));
  color*=1-.276f*pose.snarl.z*(1-smoothstep(.1f,.57f,scrunch))*(1-smoothstep(2.f,5.f,x));
  float crease=z-1.6f-.082f*(x-6.65f)*(x-6.65f);
  surround*=1-smoothstep(2.f,4.7f,abs(x-6.65f));
  color*=1-.17f*surround*(1-smoothstep(.03f,.47f,abs(crease)));
  color+=.043f*surround*(1-smoothstep(.05f,.52f,abs(crease+.49f)));
  color*=1-.145f*(1-smoothstep(.06f,.51f,abs(x-1.3f-.12f*(z-7))))*smoothstep(4.f,7.f,z)*(1-smoothstep(8.f,10.5f,z));
  color=mix(color,float3(.28f,.14f,.134f),.155f*surround);
  color+=.034f*(hash(floor(i.world*5.f))-.5f)*muzzle;
 }
 if(q.y>21 && pose.social.z>0) {
  float cheek=length(float2((x-11)/6,(z+1)/3.7f));
  color=mix(color,float3(.96f,.37f,.32f),.32f*pose.social.z*(1-smoothstep(.1f,1.f,cheek)));
 }
 if(q.y>23.5f&&q.y<29.4f&&x<11.2f&&abs(z-5.3f)<4.2f){
  float2 e=float2(q.x-copysign(6.4f,q.x),z-5.26f-.065f*(x-6.4f));
  float blink=pose.head.w;
  float width=3.35f;
  float h=pow(max(.0f,1-e.x*e.x/(width*width)),.69f);
  float lower=-1.83f*h+.35f*pose.snarl.x*h+.41f*blink*h+.7f*pose.expression.y*h;
  float upper=mix(2.13f*h-pose.snarl.z*h*(.39f-.094f*(x-6.4f)),lower,blink);
  float edge=min(width-abs(e.x),min(upper-e.y,e.y-lower));
  float2 pupil=e-pose.gaze.xy;
  float d=length(pupil)*.866f;
  float3 iris=mix(float3(.368f,.298f,.204f),float3(.097f,.064f,.056f),smoothstep(1.48f,1.93f,d));
  float rad=atan2(pupil.y,pupil.x+.0001f);
  iris*=.85f-.16f*pupil.y+.059f*cos(29*rad)+.068f*sin(47*rad+2*d);
  iris=mix(float3(.042f,.025f,.021f),iris,smoothstep(.93f,1.24f,d));
  float3 eye=mix(iris,float3(.72f,.624f,.549f)*(.68f+.06f*e.y),smoothstep(1.9f,2.1f,d));
  eye*=.55f+.45f*smoothstep(-.12f,.81f,edge);
  eye+=float3(.087f,.093f,.104f)*(1-smoothstep(.04f,1.24f,length(pupil-float2(-.21f,.76f))));
  eye+=.76f*(1-smoothstep(.16f,.56f,length(pupil-float2(-.55f,.66f))));
  eye+=.46f*(1-smoothstep(.04f,.28f,length(pupil-float2(.62f,-.41f))));
  float3 lid=mix(color,float3(.64f,.35f,.31f),.68f*blink*(1-smoothstep(1.6f,2.6f,abs(e.y))));
  lid=mix(lid,float3(.16f,.078f,.052f),1-smoothstep(.08f,.52f,abs(e.y-upper)+max(abs(e.x)-width,0.f)));
  float fold=e.y-lower;
  float socket=(1-smoothstep(1.7f,3.58f,abs(e.x)))*(1-blink);
  lid*=1-.28f*socket*(1-smoothstep(.04f,.36f,abs(fold+.17f)));
  lid+=float3(.13f,.073f,.067f)*socket*(1-smoothstep(.12f,.58f,abs(fold+.8f)));
  float lidFold=e.y-upper;
  lid*=1-.32f*socket*(1-smoothstep(.02f,.43f,abs(lidFold-.68f)));
  lid+=float3(.124f,.076f,.068f)*socket*(1-smoothstep(.1f,.57f,abs(lidFold-1.19f)));
  lid=mix(color,lid,1-smoothstep(3.43f,4.12f,abs(e.y)));
  color=mix(lid,eye,smoothstep(-.18f,.18f,edge)*(1-smoothstep(.67f,.98f,blink)));
 }
 if(q.y>25.f && x<12.f && z<2.f){
  float septum=z+9.72f-.64f*(x-2.f);
  float nostril=length(float2((x-2.03f)*.68f,septum*1.52f));
  float nose=smoothstep(32.f,36.f,q.y);
  float cleft=(1-smoothstep(.03f,.52f,x))*smoothstep(-16.f,-14.f,z)*(1-smoothstep(-11.f,-9.6f,z));
  color*=1-.38f*cleft*nose-.22f*nose*(1-smoothstep(.01f,.51f,abs(septum+.38f)))*(1-smoothstep(.5f,3.8f,x));
  color+=.084f*nose*(1-smoothstep(.14f,.86f,abs(septum-.88f)))*(1-smoothstep(.6f,3.7f,x));
  color=mix(color,float3(.17f,.076f,.058f),(1-smoothstep(.47f,1.03f,nostril))*smoothstep(34.f,36.4f,q.y));
  float snarl=pose.snarl.x;
  if(snarl>0) {
   float wrinkle=z+6.83f-.67f*x+.18f*sin(1.7f*x)+.091f*q.x*pose.snarl.w;
   float pinch=(1-smoothstep(.08f,.48f,abs(wrinkle)))+.6f*(1-smoothstep(.07f,.47f,abs(wrinkle-1.06f)));
   color*=1-.207f*snarl*pinch*(1-smoothstep(2.f,6.f,x));
   color+=.054f*snarl*(1-smoothstep(.04f,.46f,abs(wrinkle+.49f)))*(1-smoothstep(1.f,5.f,x));
   float line=z+16.14f-.009f*x*x*snarl-.057f*q.x*pose.snarl.w;
   float radius=max(0.f,1.f-x*x/(8.28f*8.28f));
   float gap=snarl*powr(radius,.56f)*(line>0?1.36f:1.55f);
   float border=max(x-8.28f,abs(line)-gap);
   if(border<0) discard_fragment();
   float flesh=snarl*(1-smoothstep(.26f,1.41f,border));
   color=mix(color,float3(.34f,.216f,.212f)+.086f*smoothstep(0.f,.85f,border),flesh);
   color*=1-.53f*snarl*(1-smoothstep(.07f,.47f,border));
   if(line<0) color+=float3(.12f,.079f,.08f)*snarl*(1-smoothstep(.06f,.37f,abs(border-.54f)))*(1-smoothstep(3.f,7.f,x));
  }
  float lip=abs(z+16.04f+.054f*x-.022f*x*x*pose.expression.y);
  color=mix(color,float3(.25f,.114f,.085f),(1-smoothstep(.18f,.69f+pose.gaze.z*.37f,lip))*(1-smoothstep(6.f,10.f,x))*(1-snarl));
  float gape=pose.expression.x;
  float aperture=length(float2(x/6.75f,(z+16.04f)/(0.3f+1.33f*gape)));
  float3 inner=mix(float3(.14f,.044f,.058f),float3(.76f,.31f,.32f),
                   1-smoothstep(.72f,1.08f,length(float2(x/4.5f,(z+17.48f)/.92f))));
  color=mix(color,inner,(1-smoothstep(.82f,1.08f,aperture))*gape);
  float laugh=pose.social.y;
  float opening=length(float2(x/5.5f,(z+16.06f-.024f*x*x)/(.3f+1.1f*laugh)));
  color=mix(color,float3(.21f,.057f,.063f),laugh*(1-smoothstep(.72f,1.08f,opening)));
  color.r+=.006f;
 }
 return float4(saturate(color),1);
}
// Each part has a 32 x 16 parameter grid. Shared positions keep seams closed.
float2 grid(uint id) {
 int cell=(id/6)%512, j=int(id%6);
 int col=cell%32+int(j==1||j==2||j==4);
 int row=cell/32+int(j==2||j==4||j==5);
 return float2(col*.19634954f,row*.0625f);
}
float3 sphere(float2 uv) {
 float lat=uv.y*M_PI_F-M_PI_2_F;
 return float3(cos(uv.x)*cos(lat),sin(uv.x)*cos(lat),sin(lat));
}
vertex Pixel snack(uint id [[vertex_id]],constant Pose& pose [[buffer(1)]],constant float4x4* bones [[buffer(2)]]){
 int part=id/(32*16*6);
 float2 uv=grid(id);
 float3 norm=sphere(uv);
 float t=pose.body.w;
 float r=smoothstep(0.f,.14f,t)*(1-smoothstep(.64f,.91f,t));
 float f=smoothstep(.08f,.755f,t);
 float3 mouth=movePoint(mix(float3(-2,48,75),float3(2.6f,46,66.4f),pose.gaze.w),1,pose);
 float3 hand=(bones[3]*float4(1,13,-5,1)).xyz;
 float3 p=mix(hand,mouth+float3(0,7,0),smoothstep(.49f,.755f,t));
 p=scene(p,pose);
 float3 shape,rgb;
 if(pose.detail.z<.5f) {
  shape=norm*float3(9,5.3f,5.8f);
  shape.z+=2.1f*norm.x*norm.x;
  rgb=mix(float3(1,.46f,.04f),float3(1,.84f,.37f),smoothstep(.88f,.99f,cos(norm.x*19)));
 } else if(pose.detail.z<1.5f) {
  if(part==0) {
   shape=norm*float3(7.5f,6.6f,8.2f);
   shape.xy*=.92f+.32f*norm.z;
   float seeds=cos(uv.x*10+floor(uv.y*8+.5f)*M_PI_F)*.5f+.5f*cos(uv.y*16*M_PI_F);
   rgb=mix(float3(.94f,.065f,.12f),float3(1,.91f,.41f),smoothstep(.69f,.99f,seeds));
  } else {
   shape=norm*float3(1.7f,3.8f,.72f);
   shape.yz=spin(shape.yz,-.43f)+float2(2.9f,7.3f);
   shape.xy=spin(shape.xy,1.256637f*part);
   rgb=float3(.28f,.69f,.13f);
  }
 } else {
  shape=norm*float3(7.9f,3.5f,7.9f);
  shape.y=3.5f*tanh(4.f*norm.y);
  float core=length(norm.xz);
  float flecks=abs(cos(3*atan2(norm.x,norm.z+.001f)));
  rgb=mix(float3(1,.91f,.56f),float3(.97f,.61f,.085f),smoothstep(.79f,.96f,core));
  rgb=mix(rgb,float3(.5f,.28f,.09f),smoothstep(.52f,.96f,flecks)*(1-smoothstep(.075f,.15f,abs(core-.37f))));
 }
 float3 angle=float3(.28f,.15f,1.12f*(1-f)-.19f);
 p+=turn(shape,angle)*r;
 Pixel result={project(p),turn(norm,angle),float4(rgb,1),float3(0),shape};
 return result;
}

vertex Pixel butterfly(uint id [[vertex_id]],constant Pose& pose [[buffer(1)]]){
 int part=id/(32*16*6);
 float2 uv=grid(id);
 float3 pos,n;
 float3 ink=float3(.042f,.061f,.13f), rgb=ink;
 float side=(part%2==0)?1.f:-1.f;
 if(part<4) {
  bool fore=part<2;
  float u=cos(uv.x)*uv.y, v=sin(uv.x)*uv.y;
  float span=(1+u)*(fore?5.2f:4.15f);
  float height=fore ? 1.15f+.55f*span+4.4f*v : -.9f-.41f*span+3.17f*v;
  float angle=pose.detail.x-.13f+.02f*height;
  pos=float3(side*span*cos(angle),span*sin(angle)+(fore?.5f:0.f),height);
  n=float3(-side*sin(angle),cos(angle),.14f);
  float rays=abs(sin(12.f*atan2(height,span+.5f)));
  rgb=mix(float3(.12f,.93f,.96f),float3(.12f,.28f,.9f),smoothstep(.18f,.89f,uv.y));
  rgb=mix(rgb,ink,.44f*(1-smoothstep(.06f,.46f,rays)));
  rgb=mix(rgb,ink,smoothstep(.74f,.85f,uv.y));
  if(uv.y>.86f && uv.y<.94f && cos(uv.x*16)>.95f) rgb=float3(1,.96f,.75f);
 } else {
  n=sphere(uv);
  if(part==4) pos=n*float3(.91f,.85f,4.35f)+float3(0,1,0);
  else {
   pos=n*float3(.22f,.22f,2.38f);
   pos.xz=spin(pos.xz,-side*.54f)+float2(side*1.28f,5.14f);
   pos.y+=1;
  }
 }
 float3 rotation=float3(pose.detail.y,0,pose.visitor.z);
 float3 p=turn(pos,rotation)*pose.visitor.w+float3(pose.visitor.x,67,pose.visitor.y+.078f*67);
 Pixel result={project(p),turn(n,rotation),float4(rgb,1),float3(0),pos};
 return result;
}

// A spinning six-panel rubber ball. Keep the specular highlight in view
// space while the painted seams and ivory end caps rotate with the ball.
vertex Pixel ball(uint id [[vertex_id]],constant Pose& pose [[buffer(1)]]) {
 float3 local=sphere(grid(id));
 float3 n=turn(local,float3(.41f,-.35f,pose.ball.z));
 float s=pose.catchHand.z;
 float3 shape=n*float3(1+.075f*s,1.f,1-.13f*s);
 float3 center=float3(pose.ball.x,75,pose.ball.y+.078f*75);
 float3 p=center+shape*10.4f*pose.ball.w;
 Pixel result={project(p),n,float4(1),float3(0,0,500),local};
 return result;
}

// Bind-space groom. Root.w follows the neck, normal.w selects the bone.
// Storing the swept tip and bend independently lets gravity bend the coat
// away from the surface at the root before it lies down at the tip.
struct Hair { half4 root, normal, sweep, dye; };
float random01(thread uint& state) {
 state=state*747796405u+2891336453u;
 uint bits=((state>>((state>>28u)+4u))^state)*277803737u;
 return float((bits>>22u)^bits)*2.3283064e-10f;
}
float3 unitOr(float3 v,float3 backup) {
 return dot(v,v)>.0001f ? normalize(v):backup;
}
float3 faceSpace(float3 p,bool hat) {
 float3 d=p-(hat?float3(2,15,88):float3(0,14,92));
 d.xy=spin(d.xy,hat?.05236f:-.08727f);
 d.xz=spin(d.xz,hat?.06981f:-.05236f);
 d.yz=spin(d.yz,hat?.17453f:.01745f);
 return d;
}
float3 fromFace(float3 v,bool hat) {
 v.yz=spin(v.yz,hat?-.17453f:-.01745f);
 v.xz=spin(v.xz,hat?-.06981f:.05236f);
 v.xy=spin(v.xy,hat?-.05236f:.08727f);
 return v;
}
float accessoryMask(float3 q,uint variant) {
 if(variant==1) {
  float3 d=q-float3(1,7,24.6f);
  float h=dot(d,float3(-.10212f,.02828f,.99437f));
  float r=sqrt(max(0.f,dot(d,d)-h*h));
  return smoothstep(-4.f,-2.4f,h)*(1-smoothstep(25.5f,27.f,r));
 }
 if(variant==0) {
  float3 d=q-float3(-13.1f,23.75f,26.25f);
  float h=dot(d,float3(-.34934f,.76787f,.53697f));
  return smoothstep(-4.2f,-1.7f,h)*(1-smoothstep(9.4f,11.4f,length(d)));
 }
 return 0;
}
// The aperture is cut out of the lip surface. Behind it are two arched
// sets of crowns, the lower gum and a dark lining, in portrait coordinates.
struct ToothVertex {
 float4 position [[position]];
 float3 normal;
 float3 tint;
 float3 local;
};
float rounded(float x,float power) { return copysign(powr(abs(x),power),x); }
vertex ToothVertex teeth(uint id [[vertex_id]],constant Pose& pose [[buffer(1)]],
                         constant float4x4* bones [[buffer(2)]]) {
 int part=id/(32*16*6);
 float3 v=sphere(grid(id));
 float3 q, tint, n=v;
 float jaw=pose.snarl.y;
 if(part==0) {
  q=float3(12.7f,1.3f,6.6f)*v+float3(0,22,-15.5f);
  tint=float3(.31f,.123f,.136f);
 } else if(part==1) {
  q=float3(7.7f,1.12f,1.39f)*v+float3(0,27.15f,-18.57f-1.34f*jaw);
  tint=float3(.382f,.19f,.203f);
 } else {
  bool lower=part>=10;
  int pair=(part-(lower?10:2))/2;
  float side=part%2==0 ? -1.f:1.f;
  bool canine=pair==2;
  // The inner incisors are broad, with a small worn notch between them.
  float x=lower ? .91f+1.79f*pair : (pair==0?1.09f:pair==1?2.92f:canine?5.41f:7.48f);
  float halfWidth=lower?.89f:(pair==0?1.045f:pair==1?.78f:canine?.892f:.82f);
  float edge=lower ? -16.5f-1.67f*jaw+.12f*side :
        (pair==0?-17.23f+.13f*side:pair==1?-16.62f-.22f*side:canine?-17.12f+.47f*side:-15.95f);
  float height=lower?1.76f:(canine?4.94f:4.55f);
  float z=rounded(v.z,canine?.82f:.53f);
  float taper=canine ? .76f+.26f*z : 1-.085f*z;
  float dx=rounded(v.x,canine?.86f:.54f)*halfWidth*taper;
  q.x=x*side+dx+(canine?.32f*side*z:.065f*side*z);
  q.y=(lower?29.26f:31.53f)+.91f*rounded(v.y,.84f);
  q.z=edge+(z+(lower?-1.f:1.f))*.5f*height+dx*side*(pair==1?.185f:-.067f);
  if(!lower && pair==0) {
   float chip=1-smoothstep(.11f,.48f,abs(dx-(side<0?.46f:-.73f)));
   q.z+=(.59f*smoothstep(.41f,1.05f,-side*dx)+.58f*chip)*(1-smoothstep(-1.f,-.57f,z));
  }
  float wear=smoothstep(.11f,.88f,lower?-z:z);
  tint=mix(float3(.876f,.772f,.554f),float3(.648f,.462f,.266f),wear);
  tint*=lower?.54f:(canine?.96f-.15f*side:1.f-.049f*side);
  n=normalize(float3(v.x*(canine?1.f:abs(v.x)),v.y,v.z*.47f));
 }
 q.y-=.049f*q.x*q.x;
 n.x+=.098f*q.x*n.y;
 bool hat=pose.gaze.w>.5f;
 float3 p=fromFace(q,hat)+(hat?float3(2,15,88):float3(0,14,92));
 p=movePoint(p,1,pose);
 n=turn(fromFace(n,hat),pose.head.xyz);
 float3 pivot=float3(0,11,81-3*pose.gaze.w);
 p.yz=pivot.yz+spin(p.yz-pivot.yz,.74f*pose.walk.x);
 p=(bones[0]*float4(p,1)).xyz;
 return {project(scene(p,pose)),n,tint,q};
}
fragment float4 enamel(ToothVertex i [[stage_in]],constant Pose& pose [[buffer(1)]]) {
 float3 n=normalize(i.normal);
 float3 q=i.local;
 float diffuse=saturate(dot(n,normalize(float3(-.32f,.92f,.27f))));
 float shine=powr(saturate(dot(n,normalize(float3(-.19f,1,.28f)))),30.f);
 float shadow=(1-.64f*smoothstep(4.f,8.5f,abs(q.x)))*(1-.6f*smoothstep(-15.7f,-13.6f,q.z));
 float3 c=(i.tint*(.56f+diffuse*.459f)+shine*.056f)*shadow;
 float atGum=smoothstep(-16.4f,-14.5f,q.z);
 c*=.973f+.054f*hash(floor(q*4.8f))-.14f*atGum;
 c*=1-.17f*smoothstep(3.f,6.f,abs(q.x))*(1-smoothstep(28.f,30.f,q.y));
 c=mix(float3(.142f,.063f,.051f),c,smoothstep(.05f,.59f,pose.snarl.x));
 return float4(c,1);
}

kernel void comb(device const Point* points [[buffer(0)]],device const uint* indices [[buffer(1)]],
                 device const uint* roots [[buffer(2)]],device Hair* hairs [[buffer(3)]],
                 constant uint& variant [[buffer(4)]],uint id [[thread_position_in_grid]]) {
 uint i=roots[id], seed=id+71u;
 Point a=points[indices[i]], b=points[indices[i+1]], c=points[indices[i+2]];
 float u=sqrt(random01(seed)), v=random01(seed);
 float4 root=mix(a.body,mix(b.body,c.body,v),u);
 float4 norm=mix(a.normal,mix(b.normal,c.normal,v),u);
 float3 p=root.xyz, n=unitOr(norm.xyz,float3(0,0,1));
 float3 base=mix(a.tint,mix(b.tint,c.tint,v),u).rgb;
 int part=int(a.face.w);
 float3 dir=float3(.12f,.03f,-1);
 float span=5.8f, density=1, lift=.41f;
 float3 dye=float3(.27f,.235f,.237f);
 float silver=.19f, contrast=1;
 float3 wave=sin(p.zxy*.52f+p.yzx*.29f)+.6f*cos(p.yzx*.87f-p.xyz*.43f);
 if(part==0) {
  bool hat=variant==1;
  float3 q=faceSpace(p,hat);
  float x=abs(q.x), z=q.z, side=tanh(clamp(q.x*.68f+.23f*wave.y,-5.f,5.f));
  float mane=smoothstep(-32.f,-16.f,z)*smoothstep(-15.f,12.f,q.y)*(1-smoothstep(29.f,38.f,x));
  float chest=smoothstep(17.f,40.f,p.y)*(1-smoothstep(26.f,39.f,abs(p.x)))*(1-smoothstep(64.f,82.f,p.z));
  float brow=smoothstep(6.f,14.f,z)*smoothstep(8.f,22.f,q.y);
  float whisker=smoothstep(17.f,30.f,q.y)*(1-smoothstep(-6.f,3.f,z))*smoothstep(-19.f,-11.f,z);
  float ruff=smoothstep(7.f,15.f,x)*(1-smoothstep(-10.f,2.f,z));
  float chin=(1-smoothstep(5.f,14.f,x))*(1-smoothstep(-19.f,-13.f,z));
  float crown=smoothstep(16.f,28.f,z);
  float3 facial=float3(side*(.33f+.87f*brow+1.12f*whisker+.67f*crown-.56f*ruff),
                  -.42f+1.12f*brow-1.6f*crown,-1+.54f*brow+.86f*whisker+.38f*crown);
  dir=mix(float3(.3f*tanh(p.x*.22f),-.23f,-1),fromFace(facial,hat),mane);
  span=mix(mix(6.7f,3.85f,chest),6.7f+1.3f*ruff-2.1f*whisker-2.5f*chin-2.1f*crown,mane);
  lift=mix(.47f-.13f*chest,.44f-.15f*whisker-.1f*crown,mane);
  // Avoid the bare, pink eye mask and projecting muzzle. Use a softer
  // transition along the silver whisker pads and below the lower lip.
  float width=4.2f+8.45f*exp(-powr(abs(z-5.f)/5.1f,2.f))+3.9f*smoothstep(5.f,14.f,-z);
  float skin=smoothstep(16.f,24.f,q.y)*(1-smoothstep(width-2.2f,width+3.1f,x))
           *smoothstep(-19.f,-15.8f,z)*(1-smoothstep(10.9f,15.f,z+.028f*x*x));
  density=(1-skin)*(1-accessoryMask(q,variant));
  span*=mix(.36f,1.f,density);
  if(variant==0) span*=mix(.20f,1.f,smoothstep(9.f,16.f,length(q-float3(-13.1f,23.75f,26.25f))));
  // Short, brushed fur on the underside that becomes visible mid-stride.
  float seat=1-smoothstep(0.f,5.f,p.z);
  dir=mix(dir,float3(.21f*tanh(clamp(p.x,-5.f,5.f)),-.86f,-.41f),seat);
  span*=1-.59f*seat;
  float3 flank=mix(float3(.279f,.211f,.179f),float3(.406f,.309f,.246f),smoothstep(26.f,65.f,p.z));
  flank=mix(flank,float3(.228f,.186f,.169f),1-smoothstep(-29.f,14.f,p.y));
  // A pale centre grades into honey at the flanks and throat.
  float bib=exp(-dot(p.xz-float2(0,51), (p.xz-float2(0,51))*float2(.0021f,.0025f)));
  float3 belly=base*mix(float3(.986f,.91f,.752f),float3(.985f,1.005f,.958f),bib);
  dye=mix(flank,belly,chest);
  float3 face=mix(base*float3(.80f,.76f,.70f),float3(.31f,.245f,.206f),.24f);
  float mask=smoothstep(16.f,26.f,q.y)*(1-smoothstep(1.f,9.f,abs(z-3.f)))*(1-smoothstep(12.f,20.f,x));
  face=mix(face,float3(.298f,.243f,.225f),mask*.6f);
  face=mix(face,float3(.577f,.542f,.53f),whisker*.81f);
  face=mix(face,float3(.177f,.135f,.119f),chin);
  face=mix(face,float3(.433f,.341f,.32f),.88f*skin);
  dye=mix(dye,face,mane);
  dye=mix(dye,float3(.25f,.191f,.16f),seat);
  dye*=1.f-.127f*chest;
  silver=mix(.19f,.29f,mane)-.12f*chest;
  contrast-=.42f*chest;
 } else if(part==3 || part==6 || part==9) {
  dir=float3(.05f,1,-.28f);
  span=3.35f;
  density=smoothstep(.02f,.65f,n.z)*(1-smoothstep(7.f,17.f,p.y));
  lift=.26f;
  dye=mix(dye,base,.4f);
  silver=.10f;
 } else {
  float knee=part==4||part==7 ? smoothstep(13.f,34.f,-p.z) : smoothstep(-21.f,0.f,p.z);
  dye=base*float3(.797f,.787f,.732f);
  if(part>3) dye=mix(dye,float3(.61f,.447f,.34f),knee*.33f);
  span=part<=2?6.2f:5.4f;
  dir.x=.18f*sin(p.y*.14f);
 }
 // Neighbouring fibres part in small locks. A second population of
 // longer guard hairs breaks up the outside edge.
 dir+=wave*.148f;
 float3 tangent=unitOr(dir-n*dot(n,dir),float3(1,0,0));
 float3 crosswise=cross(n,tangent);
 float guardHair=step(.84f,random01(seed));
 float jitter=random01(seed)-.5f;
 span*=.54f+.56f*random01(seed)+guardHair*.27f;
 lift+=.29f*(random01(seed)-.5f)+.09f*guardHair;
 float3 sweep=span*(tangent+lift*n+crosswise*jitter*.86f);
 float width=(.15f+.137f*random01(seed))*(1-.37f*guardHair);
 float value=random01(seed);
 dye*=.97f+contrast*(.46f*(value-.5f)+.056f*wave.x);
 dye+=float3(1,.985f,.97f)*silver*smoothstep(.78f,1.f,value);
 // Feather the root boundary instead of leaving a line of dark stubble.
 width*=smoothstep(.0f,.84f,density);
 if(random01(seed)>sqrt(density) || density<.02f) width=0;
 hairs[id]={half4(root),half4(float4(n,part)),half4(float4(sweep,width)),half4(float4(dye,norm.w))};
}

struct Fibre {
 float4 position [[position]];
 half4 shade [[centroid_no_perspective]];
};
vertex Fibre strand(uint id [[vertex_id]],device const Hair* hair [[buffer(0)]],
                    constant Pose& pose [[buffer(1)]],constant float4x4* bones [[buffer(2)]],
                    constant float2& detail [[buffer(3)]]) {
 float pixel=detail.x;
 Hair h=hair[(id/5)*uint(detail.y)];
 float width=h.sweep.w*detail.y;
 if(width==0) return {float4(2,2,2,1),half4(0)};
 float3 p=float3(h.root.xyz), n=float3(h.normal.xyz), sweep=float3(h.sweep.xyz);
 int part=int(h.normal.w);
 float w=h.root.w, up=pose.walk.x, ao=h.dye.w;
 float3 q=part==0 ? faceSpace(p,pose.gaze.w>.5f):float3(0);
 if(part==0 && pose.snarl.x>0 && q.y>21.f) {
  float edge=length(float2(q.x/10.7f,(q.z+16.1f)/5.12f));
  width*=mix(1.f,smoothstep(.75f,1.13f,edge),pose.snarl.x);
 }
 deform(p,n,sweep,ao,q,part,w,pose,bones);
 float3 view=normalize(float3(0,1,.078f));
 float3 key=normalize(float3(-.46f,.64f,.68f));
 float3 normal=n;
 normal.xy=spin(normal.xy,-1.22f*pose.walk.z*up);
 normal.xz=spin(normal.xz,pose.body.z);
 float facing=dot(normal,view);
 if(facing<-.42f) return {float4(2,2,2,1),half4(0)};
 uint k=id%5;
 float t=k==4?1.f:(k>=2?.46f:0.f);
 // The loose ends trail the stride and settle under gravity when she
 // raises the forearm. The root stays planted, including during a hold.
 float slack=smoothstep(2.f,8.f,length(sweep));
 sweep.z-=slack*(.72f*up+.9f*pose.action.x*float(part==2));
 sweep.x+=slack*(.53f*pose.action.y*float(part==2)+.55f*up*pose.walk.w*sin(6.283185f*pose.walk.y));
 float3 mid=sweep*.46f+n*(.144f*length(sweep));
 float3 v=p+(k==4?sweep:(k>=2?mid:float3(0)));
 float4 clip=project(scene(v,pose));
 float2 along=project(scene(p+sweep,pose)).xy-project(scene(p,pose)).xy;
 float2 side=along*rsqrt(max(1.e-9f,dot(along,along)));
 float actual=max(pixel*1.28f,width);
 float scale=k==4 ? 0.f : (k>=2 ? .72f:1.f);
 clip.xy+=float2(-side.y,side.x)*(k%2==0?1.f:-1.f)*scale*actual/FRAME_SPAN;
 float soft=1-saturate(facing);
 float diffuse=saturate(dot(normal,key)*.68f+.32f);
 float3 light=float3(.575f,.595f,.65f)+diffuse*float3(.54f,.51f,.46f);
 float3 rgb=float3(h.dye.rgb)*light*(.43f+.59f*sqrt(ao));
 // A broad glint across the hair shaft, strongest on silver guard hairs.
 float3 axis=sweep;
 axis.xy=spin(axis.xy,-1.22f*pose.walk.z*up);
 axis.xz=spin(axis.xz,pose.body.z);
 float hDot=dot(unitOr(axis,float3(0,0,1)),normalize(key+view));
 float shine=powr(saturate(1-hDot*hDot),14.f)*diffuse;
 rgb+=.066f*shine*ao;
 rgb*=.86f+.25f*t;
 rgb+=(.053f*t+.21f*soft*soft*saturate(normal.z+.55f))*ao;
 float alpha=(k==4?.045f:(k>=2?.65f:.47f))*width/actual*smoothstep(-.42f,-.04f,facing);
 return {clip,half4(float4(saturate(rgb)*alpha,alpha))};
}
fragment half4 fibre(Fibre i [[stage_in]]) { return i.shade; }

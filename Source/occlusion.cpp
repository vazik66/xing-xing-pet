#include <cmath>
#include <vector>
#include <algorithm>
using namespace std;
struct Vec {
 float x,y,z;
 float dot(Vec v) const {return x*v.x+y*v.y+z*v.z;}
 Vec cross(Vec b) const {return {y*b.z-z*b.y,z*b.x-x*b.z,x*b.y-y*b.x};}
};
extern "C" void bake(int n, int nf, Vec* p,Vec* normals,int* idx,float* out){
 constexpr int S=768, D=64;
 vector<Vec> screen(n); vector<float> depth(S*S),weight(n);
 for (int j=0;j<D;j++){
  float t=2.39996323f*j,h=1-2*(j+.5f)/D,r=sqrt(1-h*h);
  Vec eye={cosf(t)*r,sinf(t)*r,h},left={-sinf(t),cosf(t),0},up=eye.cross(left);
  for(int i=0;i<n;i++){
   Vec v=p[i];v.z-=60;
   screen[i]={v.dot(left)*4.2f+S/2,v.dot(up)*4.2f+S/2,v.dot(eye)};
  }
  fill(depth.begin(),depth.end(),-1000);
  for(int f=0;f<nf*3;f+=3){
   Vec a=screen[idx[f]],b=screen[idx[f+1]],c=screen[idx[f+2]];
   float det=(b.x-a.x)*(c.y-a.y)-(b.y-a.y)*(c.x-a.x);
   if(abs(det)<.00001f)continue;
   int x1=min({a.x,b.x,c.x}),x2=max({a.x,b.x,c.x}),y1=min({a.y,b.y,c.y}),y2=max({a.y,b.y,c.y});
   for(int y=y1;y<=y2;y++)for(int x=x1;x<=x2;x++){
    float u=((x-a.x)*(c.y-a.y)-(y-a.y)*(c.x-a.x))/det,v=((b.x-a.x)*(y-a.y)-(b.y-a.y)*(x-a.x))/det;
    if(u>=0&&v>=0&&u+v<=1) depth[y*S+x]=max(depth[y*S+x],a.z+(b.z-a.z)*u+(c.z-a.z)*v);
   }
  }
  for(int i=0;i<n;i++){
   float w=max(0.f,normals[i].dot(eye));
   Vec v=screen[i];
   weight[i]+=w;
   if(depth[int(v.y+.5f)*S+int(v.x+.5f)]<v.z+.34f)out[i]+=w;
  }
 }
 for(int i=0;i<n;i++)out[i]/=max(weight[i],.01f);
}

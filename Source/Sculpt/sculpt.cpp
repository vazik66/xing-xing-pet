#include <cmath>
#include <algorithm>
#include <cstdint>
using namespace std;
struct V{
 float x,y,z;
 V operator+(V a)const{return {x+a.x,y+a.y,z+a.z};}
 V operator-(V a)const{return {x-a.x,y-a.y,z-a.z};}
 V operator*(float f)const{return {x*f,y*f,z*f};}
 float dot(V a)const{return x*a.x+y*a.y+z*a.z;}
 float norm()const{return sqrtf(dot(*this));}
};
float *field,h;
uint8_t *mats;
int X,Y,Z;
V origin;
extern "C" void init(float*d,uint8_t*m,int nx,int ny,int nz,float step,V o){
 field=d;mats=m;X=nx;Y=ny;Z=nz;h=step;origin=o;
}
inline float smoothmin(float a,float b,float k){
 if(k<.0001)return min(a,b);
 float t=max(k-fabsf(a-b),0.f);
 return min(a,b)-.25f*t*t/k;
}
template<class F> void apply(V p,V ext,float k,int mat,F fn){
 V l=(p-ext-origin)*(1/h),u=(p+ext-origin)*(1/h);
 int x0=max((int)l.x,0),x1=min(X,(int)u.x+2),y0=max((int)l.y,0),y1=min(Y,(int)u.y+2),z0=max((int)l.z,0),z1=min(Z,(int)u.z+2);
 for(int z=z0;z<z1;z++)for(int y=y0;y<y1;y++){
 int i=(z*Y+y)*X+x0;
 V v={0,origin.y+y*h-p.y,origin.z+z*h-p.z};
 for(int x=x0;x<x1;x++,i++){
 v.x=origin.x+x*h-p.x;
 float a=field[i],b=fn(v);
 if(mat<0){field[i]=-smoothmin(-a,b,k);}
 else {field[i]=smoothmin(a,b,k); if(b<a) mats[i]=mat;}
 }
 }
}
extern "C" void oval(V p,V r,V a,V b,V c,float k,int mat,float power){
 float m=min({r.x,r.y,r.z}),e=max(1.6f,k);
 V ext={fabsf(a.x*r.x)+fabsf(b.x*r.y)+fabsf(c.x*r.z)+e,fabsf(a.y*r.x)+fabsf(b.y*r.y)+fabsf(c.y*r.z)+e,fabsf(a.z*r.x)+fabsf(b.z*r.y)+fabsf(c.z*r.z)+e};
 a=a*(1/r.x);b=b*(1/r.y);c=c*(1/r.z);
 apply(p,ext,k,mat,[&](V v){
 float x=v.dot(a),y=v.dot(b),z=v.dot(c);
 if(power<0)return m*(powf(powf(x*x+y*y,-power*.5f)+powf(fabsf(z),-power),-1.f/power)-1);
 if(power!=2)return m*(powf(powf(fabsf(x),power)+powf(fabsf(y),power)+powf(fabsf(z),power),1/power)-1);
 float q=x*x+y*y+z*z;
 float g=x*x/(r.x*r.x)+y*y/(r.y*r.y)+z*z/(r.z*r.z);
 return (sqrtf(q)-1)*sqrtf((q+.0001f)/(g+.0001f/(m*m)));
 });
}
extern "C" void stroke(V a,V b,float r,float s,float k,int mat){
 V d=b-a;
 float len=d.norm(),dr=s-r;
 if(len<.0001f)return;
 V t=d*(1/len);
 float bulge=dr/sqrtf(max(.0001f,len*len-dr*dr));
 float e=max(r,s)+max(k,.7f);
 V ext={.5f*fabsf(d.x)+e,.5f*fabsf(d.y)+e,.5f*fabsf(d.z)+e};
 apply((a+b)*.5f,ext,k,mat,[&](V v){
 float x=v.dot(t),y2=max(0.f,v.dot(v)-x*x);
 float w=clamp(x+sqrtf(y2)*bulge,-.5f*len,.5f*len);
 return sqrtf((x-w)*(x-w)+y2)-(.5f*(r+s)+dr*w/len);
 });
}
extern "C" void etch(int count,V* pts,V* cross,V* axis, float* phase,float* amp){
 float* bump=new float[X*Y*Z]();
 for(int i=0;i<count;i++){
 V p=pts[i],c=cross[i],a=axis[i];
 float w=phase[i],r=4.25;
 V l=(p-origin)*(1/h),v;
 int m=int(r/h)+1;
 for(int z=max(0,int(l.z)-m);z<=min(Z-1,int(l.z)+m);z++){
 v.z=z*h+origin.z-p.z;
 for(int y=max(0,int(l.y)-m);y<=min(Y-1,int(l.y)+m);y++){
 v.y=y*h+origin.y-p.y;
 float t=v.z*v.z+v.y*v.y;
 if(t>r*r)continue;
 for(int x=max(0,int(l.x)-m);x<=min(X-1,int(l.x)+m);x++){
 int j=(z*Y+y)*X+x;
 if(fabsf(field[j])>1.3f||mats[j]==0)continue;
 v.x=x*h+origin.x-p.x;
 float u=v.dot(a);
 float f=1-(t+v.x*v.x-.72f*u*u)/(r*r);
 if(f>0){
 float arg=v.dot(c)+.094f*u*u;
 bump[j]+=amp[i]*f*f*(.108f*cosf(arg+w)+.122f*cosf(.5f*arg+2*w));
 }
 }}}
 }
 for(int j=0;j<X*Y*Z;j++)if(bump[j]!=0){
 float t=bump[j];
 field[j]+=t/sqrtf(1+2.6f*t*t);
 }
 delete[] bump;
}
extern "C" void closefield(){
 int off[128],n=0;
 for(int k=-2;k<=2;k++)for(int j=-2;j<=2;j++)for(int i=-2;i<=2;i++)if(i*i+j*j+k*k<=5)off[n++]=(k*Y+j)*X+i;
 int N=X*Y*Z;
 float *work=new float[N];
 for(int i=0;i<N;i++){
 float a=field[i];
 if(fabsf(a)<1.6f&&i>3*X*Y&&i<N-3*X*Y)for(int j=0;j<n;j++)a=min(a,field[i+off[j]]);
 work[i]=a;
 }
 for(int i=3*X*Y;i<N-3*X*Y;i++){
 if(fabsf(field[i])>.72f)continue;
 float a=field[i];
 a=work[i];for(int j=0;j<n;j++)a=max(a,work[i+off[j]]);
 field[i]=min(field[i],a);
 }
 delete[]work;
}
extern "C" void profile(V p,V a,V b,V c,float *d,uint8_t* matskin){
 V l=(p-origin)*(1/h);
 int m=int(53/h);
 for(int z=max(0,int(l.z)-m);z<=min(Z-1,int(l.z)+m);z++)for(int y=max(0,int(l.y)-m);y<=min(Y-1,int(l.y)+m);y++)for(int x=max(0,int(l.x)-m);x<=min(X-1,int(l.x)+m);x++){
 V q=V{x*h,y*h,z*h}+origin-p;
 float u=fabsf(a.dot(q)),v=b.dot(q),w=c.dot(q);
 if(v<6||u>=29.9||w<=-26.9||w>=29.9)continue;
 int i=(z*Y+y)*X+x;
 int j=int(10*u)+301*int(10*(w+27));
 float tx=u*10-int(u*10),tz=(w+27)*10-int((w+27)*10);
 float dy=(1-tz)*((1-tx)*d[j]+tx*d[j+1])+tz*((1-tx)*d[j+301]+tx*d[j+302]);
 float fade=clamp(min({(v-6)/6,(29.9f-u)/9,(26.9f+w)/6,(29.9f-w)/10}),0.f,1.f);
 fade=fade*fade*(3-2*fade);
 float edge=clamp(min({(w+21)/4,(23-w)/6,(23-u)/5}),0.f,1.f);
 float val=smoothmin(v-dy,field[i],3.8f);
 field[i]+=(val+(v-dy-val)*edge-field[i])*fade;
 if(fade>.32)mats[i]=matskin[j]?3:0;
 }
}

#include <stdint.h>
#include <stddef.h>
#include <stdlib.h>
#include <string.h>
#include <math.h>

#if defined(__GNUC__)
#define L3_EXPORT __attribute__((visibility("default")))
#else
#define L3_EXPORT
#endif

typedef struct { float x,y,r,g,b,a,u,v; } L3Vertex;

static float clampf(float v, float lo, float hi) {
    return v < lo ? lo : (v > hi ? hi : v);
}
static int clampi(int v, int lo, int hi) {
    return v < lo ? lo : (v > hi ? hi : v);
}
static int iround(double v) { return (int)floor(v + 0.5); }
static void setv(L3Vertex *v, float x, float y, float r, float g, float b, float a, float u, float vv) {
    v->x=x; v->y=y; v->r=r; v->g=g; v->b=b; v->a=a; v->u=u; v->v=vv;
}

L3_EXPORT int l3_version(void) { return 1; }

L3_EXPORT int l3_rr_mask_size(int M, int lw) {
    if (M < 0) return 0;
    return 2*M + 2 + (lw > 0 ? 2 : 0);
}

L3_EXPORT void l3_rr_mask(void *out, int M, int lw) {
    if (!out || M < 1 || lw < 0) return;
    int pad = lw > 0 ? 1 : 0;
    int N = 2*M + 2 + 2*pad;
    uint32_t *dst = (uint32_t*)out;
    uint32_t transparent_white = 0xFFFFFF00u;
    for (int i=0; i<N*N; ++i) dst[i] = transparent_white;
    int half = N/2;
    double c = (double)(M + 1 + pad);
    double fM = (double)M, fLw = (double)lw;
    double o2=(fM+0.5)*(fM+0.5), i2=(fM-0.5)*(fM-0.5);
    double kFull=(fM-fLw+0.5)*(fM-fLw+0.5);
    double kHole=(fM-fLw-0.5)*(fM-fLw-0.5);
    for (int py=0; py<half; ++py) {
        double dy=fabs((double)py+0.5-c);
        double qy=fmax(dy-1.0,0.0), qy2=qy*qy;
        int my=N-1-py;
        for (int px=0; px<half; ++px) {
            double dx=fabs((double)px+0.5-c);
            double qx=fmax(dx-1.0,0.0);
            double dd2=qx*qx+qy2;
            if (dd2 >= o2) continue;
            int full = dd2 <= i2;
            if (lw > 0) {
                if (dd2 <= kHole) continue;
                if (dd2 < kFull) full=0;
            }
            int a=255;
            if (!full) {
                double d=sqrt(dd2);
                double cov=fmax(0.0,fmin(1.0,0.5-(d-fM)));
                if (lw > 0) {
                    double ci=fmax(0.0,fmin(1.0,0.5+(d-(fM-fLw))));
                    cov*=ci;
                }
                a=clampi(iround(cov*255.0),0,255);
            }
            uint32_t col=0xFFFFFF00u | (uint32_t)a;
            int mx=N-1-px;
            dst[py*N+px]=col; dst[py*N+mx]=col;
            dst[my*N+px]=col; dst[my*N+mx]=col;
        }
    }
}

L3_EXPORT void l3_line_tex(void *out, int W, int H) {
    if (!out || W<=0 || H<=0) return;
    uint32_t *p=(uint32_t*)out;
    for (int y=0;y<H;++y) for (int x=0;x<W;++x) {
        double d=fabs((((double)x+0.5)/(double)W-0.5)*2.0);
        double cov=fmax(0.0,fmin(1.0,1.0-d));
        p[y*W+x]=0xFFFFFF00u | (uint32_t)clampi(iround(cov*255.0),0,255);
    }
}

L3_EXPORT void l3_pixel_fill(void *p, int w, int h, int r, int g, int b, int a) {
    if (!p || w<=0 || h<=0) return;
    uint32_t c=((uint32_t)(r&255)<<24)|((uint32_t)(g&255)<<16)|((uint32_t)(b&255)<<8)|(uint32_t)(a&255);
    uint32_t *q=(uint32_t*)p;
    for (int i=0;i<w*h;++i) q[i]=c;
}
L3_EXPORT void l3_pixel_fill_span(void *p, int w, int h, int x, int y, int len, int r, int g, int b, int a) {
    if (!p || len<=0 || y<0 || y>=h || w<=0) return;
    int x1=x+len;
    if (x<0) x=0; if (x1>w) x1=w;
    if (x1<=x) return;
    uint32_t c=((uint32_t)(r&255)<<24)|((uint32_t)(g&255)<<16)|((uint32_t)(b&255)<<8)|(uint32_t)(a&255);
    uint32_t *row=(uint32_t*)p + y*w+x;
    for (int i=0;i<x1-x;++i) row[i]=c;
}
L3_EXPORT void l3_pixel_fill_rect(void *p, int w, int h, int x, int y, int bw, int bh, int r, int g, int b, int a) {
    if (!p || bw<=0 || bh<=0 || w<=0 || h<=0) return;
    int x0=clampi(x,0,w), x1=clampi(x+bw,0,w);
    int y0=clampi(y,0,h), y1=clampi(y+bh,0,h);
    if (x1<=x0 || y1<=y0) return;
    uint32_t c=((uint32_t)(r&255)<<24)|((uint32_t)(g&255)<<16)|((uint32_t)(b&255)<<8)|(uint32_t)(a&255);
    uint32_t *q=(uint32_t*)p;
    for (int yy=y0;yy<y1;++yy) for (int xx=x0;xx<x1;++xx) q[yy*w+xx]=c;
}

static int push_line(float *buf, int vn, double x1,double y1,double x2,double y2,double cr,double cg,double cb,double ca) {
    double dx=x2-x1, dy=y2-y1, len=sqrt(dx*dx+dy*dy);
    if (len<=0.0001) return vn;
    double nx=-dy/len, ny=dx/len;
    const double px[6]={x1+nx,x2+nx,x2-nx,x1+nx,x2-nx,x1-nx};
    const double py[6]={y1+ny,y2+ny,y2-ny,y1+ny,y2-ny,y1-ny};
    const float uu[6]={0,0,1,0,1,1};
    for (int k=0;k<6;++k) {
        float *v=buf+(vn+k)*8;
        v[0]=(float)px[k]; v[1]=(float)py[k];
        v[2]=(float)cr; v[3]=(float)cg; v[4]=(float)cb; v[5]=(float)ca;
        v[6]=uu[k]; v[7]=0.25f;
    }
    return vn+6;
}
L3_EXPORT int l3_push_aa_line(void *buf,int vn,double x1,double y1,double x2,double y2,double r,double g,double b,double a) {
    if (!buf) return vn;
    return push_line((float*)buf,vn,x1,y1,x2,y2,r,g,b,a);
}
L3_EXPORT int l3_edge_aa(void *buf,int vn,const double *p,int segs) {
    if (!buf || !p || segs<=0) return vn;
    double x1=p[0],y1=p[1],x2=p[2],y2=p[3];
    double r1=p[4],g1=p[5],b1=p[6],a1=p[7];
    double r2=p[8],g2=p[9],b2=p[10],a2=p[11];
    double dx=(x2-x1)/segs,dy=(y2-y1)/segs;
    double dr=(r2-r1)/segs,dg=(g2-g1)/segs,db=(b2-b1)/segs,da=(a2-a1)/segs;
    for(int i=0;i<segs;++i) {
        double t0=i,t1=i+1,tm=(t0+t1)*0.5;
        vn=push_line((float*)buf,vn,x1+dx*t0,y1+dy*t0,x1+dx*t1,y1+dy*t1,
                     r1+dr*tm,g1+dg*tm,b1+db*tm,a1+da*tm);
    }
    return vn;
}

L3_EXPORT int l3_pie_segs(double a0,double a1) {
    double span=a1-a0;
    if(span>=360.0) span=359.999;
    if(span<=0.0) return 0;
    int n=(int)(span/6.0);
    if(n<6)n=6; if(n>120)n=120;
    return n;
}
L3_EXPORT int l3_pie_body(void *out,double cx,double cy,double r,double a0,double a1,int cr,int cg,int cb,int ca,int soft) {
    if(!out || r<=0.0) return 0;
    double span=a1-a0; if(span>=360.0) span=359.999; if(span<=0.0) return 0;
    int segs=l3_pie_segs(a0,a0+span);
    float fr=(float)(cr/255.0),fg=(float)(cg/255.0),fb=(float)(cb/255.0),fa=(float)(ca/255.0);
    double rf=soft ? r-0.5 : r, d2r=3.14159265/180.0;
    L3Vertex *v=(L3Vertex*)out;
    for(int i=0;i<segs;++i) {
        double p1=(a0+span*i/segs)*d2r, p2=(a0+span*(i+1)/segs)*d2r;
        int k=i*3;
        setv(&v[k],(float)cx,(float)cy,fr,fg,fb,fa,0,0);
        setv(&v[k+1],(float)(cx+rf*cos(p1)),(float)(cy+rf*sin(p1)),fr,fg,fb,fa,0,0);
        setv(&v[k+2],(float)(cx+rf*cos(p2)),(float)(cy+rf*sin(p2)),fr,fg,fb,fa,0,0);
    }
    return segs*3;
}
L3_EXPORT int l3_pie_rim(void *out,double cx,double cy,double r,double a0,double a1,int cr,int cg,int cb,int ca,int soft) {
    if(!out || !soft || r<=0.0) return 0;
    double span=a1-a0; if(span>=360.0) span=359.999; if(span<=0.0) return 0;
    int segs=l3_pie_segs(a0,a0+span);
    double d2r=3.14159265/180.0, rf=r-0.5;
    double fr=cr/255.0,fg=cg/255.0,fb=cb/255.0,fa=ca/255.0;
    int vn=0;
    for(int i=0;i<segs;++i) {
        double p1=(a0+span*i/segs)*d2r,p2=(a0+span*(i+1)/segs)*d2r;
        vn=push_line((float*)out,vn,cx+rf*cos(p1),cy+rf*sin(p1),cx+rf*cos(p2),cy+rf*sin(p2),fr,fg,fb,fa);
    }
    vn=push_line((float*)out,vn,cx,cy,cx+rf*cos(a0*d2r),cy+rf*sin(a0*d2r),fr,fg,fb,fa);
    return vn;
}

L3_EXPORT int l3_mask9_verts(void *out,int M,double x,double y,double w,double h,double r,double corner,double cr,double cg,double cb,double ca) {
    if(!out || M<0) return 0;
    int N=2*M+2; double inv=1.0/N, ox=x+r-corner, oy=y+r-corner;
    double midW=w-2*r,midH=h-2*r;
    L3Vertex *v=(L3Vertex*)out; int vn=0;
    for(int cc=0;cc<3;++cc) {
        double sx=0,sw=(double)M;
        if(cc==1){sx=M;sw=2.0;} if(cc==2)sx=M+2;
        double dx=ox,dw=corner;
        if(cc==1){dx=x+r;dw=midW;} if(cc==2)dx=x+w-r;
        for(int rr=0;rr<3;++rr) {
            double sy=0,sh=(double)M;
            if(rr==1){sy=M;sh=2.0;} if(rr==2)sy=M+2;
            double dy=oy,dh=corner;
            if(rr==1){dy=y+r;dh=midH;} if(rr==2)dy=y+h-r;
            if(dw<=0)dw=0; if(dh<=0)dh=0;
            float u0=(float)(sx*inv),u1=(float)((sx+sw)*inv);
            float v0=(float)(sy*inv),v1=(float)((sy+sh)*inv);
            setv(&v[vn],(float)dx,(float)dy,(float)cr,(float)cg,(float)cb,(float)ca,u0,v0);
            setv(&v[vn+1],(float)(dx+dw),(float)dy,(float)cr,(float)cg,(float)cb,(float)ca,u1,v0);
            setv(&v[vn+2],(float)(dx+dw),(float)(dy+dh),(float)cr,(float)cg,(float)cb,(float)ca,u1,v1);
            setv(&v[vn+3],(float)dx,(float)(dy+dh),(float)cr,(float)cg,(float)cb,(float)ca,u0,v1);
            vn+=4;
        }
    }
    return vn;
}
L3_EXPORT void l3_tex_batch_verts(void *verts,void *idx,const float *entries,int count) {
    if(!verts || !idx || !entries || count<=0) return;
    L3Vertex *v=(L3Vertex*)verts; int32_t *ix=(int32_t*)idx;
    for(int k=0;k<count;++k) {
        const float *e=entries+k*9; double dx=e[0],dy=e[1],dw=e[2],dh=e[3],alpha=e[4];
        double u0=e[5],v0=e[6],u1=e[7],v1=e[8]; int vi=k*4;
        setv(&v[vi],dx,dy,1,1,1,alpha,u0,v0);
        setv(&v[vi+1],dx+dw,dy,1,1,1,alpha,u1,v0);
        setv(&v[vi+2],dx+dw,dy+dh,1,1,1,alpha,u1,v1);
        setv(&v[vi+3],dx,dy+dh,1,1,1,alpha,u0,v1);
        int o=k*6; ix[o]=vi;ix[o+1]=vi+1;ix[o+2]=vi+2;ix[o+3]=vi;ix[o+4]=vi+2;ix[o+5]=vi+3;
    }
}

static void unpack_rgba(uint32_t c,float alpha_scale,float *r,float *g,float *b,float *a) {
    int aa=(int)((c>>24)&255);
    *r=(float)((c>>16)&255)/255.0f;
    *g=(float)((c>>8)&255)/255.0f;
    *b=(float)(c&255)/255.0f;
    if(alpha_scale<1.0f) aa=(int)((double)aa*alpha_scale);
    *a=(float)aa/255.0f;
}
static uint32_t mix_color(uint32_t a,uint32_t b,double t) {
    if(t<0)t=0;if(t>1)t=1;
    int ar=(a>>16)&255,ag=(a>>8)&255,ab=a&255,aa=(a>>24)&255;
    int br=(b>>16)&255,bg=(b>>8)&255,bb=b&255,ba=(b>>24)&255;
    int r=(int)(ar+(br-ar)*t),g=(int)(ag+(bg-ag)*t),bl=(int)(ab+(bb-ab)*t),al=(int)(aa+(ba-aa)*t);
    return ((uint32_t)(al&255)<<24)|((uint32_t)(r&255)<<16)|((uint32_t)(g&255)<<8)|(uint32_t)(bl&255);
}
static void grad_rect(L3Vertex *v,double x,double y,double w,double h,uint32_t c1,uint32_t c2,int dir,float alpha_scale) {
    float r1,g1,b1,a1,r2,g2,b2,a2;
    unpack_rgba(c1,alpha_scale,&r1,&g1,&b1,&a1); unpack_rgba(c2,alpha_scale,&r2,&g2,&b2,&a2);
    float x2=(float)(x+w),y2=(float)(y+h);
    setv(&v[0],(float)x,(float)y,dir==1?r1:r1,dir==1?g1:g1,dir==1?b1:b1,dir==1?a1:a1,0,0);
    setv(&v[1],x2,(float)y,dir==1?r2:r1,dir==1?g2:g1,dir==1?b2:b1,dir==1?a2:a1,0,0);
    setv(&v[2],x2,y2,dir==1?r2:r2,dir==1?g2:g2,dir==1?b2:b2,dir==1?a2:a2,0,0);
    setv(&v[3],(float)x,(float)y,dir==1?r1:r1,dir==1?g1:g1,dir==1?b1:b1,dir==1?a1:a1,0,0);
    setv(&v[4],x2,y2,dir==1?r2:r2,dir==1?g2:g2,dir==1?b2:b2,dir==1?a2:a2,0,0);
    setv(&v[5],(float)x,y2,dir==1?r1:r2,dir==1?g1:g2,dir==1?b1:b2,dir==1?a1:a2,0,0);
}
L3_EXPORT int l3_grad_rounded_quads(void *out,int maxq,double x,double y,double w,double h,double rad,uint32_t c1,uint32_t c2,int dir,double alpha_scale) {
    if(!out || maxq<0 || w<=0 || h<=0) return 0;
    if(rad>w*0.5)rad=w*0.5; if(rad>h*0.5)rad=h*0.5;
    double step=h>200.0?2.0:1.0, yy=y; int qn=0;
    L3Vertex *v=(L3Vertex*)out;
    while(yy<y+h) {
        double hh=step; if(yy+hh>y+h)hh=y+h-yy;
        double mid=yy+hh*0.5,inset=0;
        if(mid<y+rad){double d=y+rad-mid,q=rad*rad-d*d;if(q<0)q=0;inset=rad-sqrt(q);}
        else if(mid>y+h-rad){double d=mid-(y+h-rad),q=rad*rad-d*d;if(q<0)q=0;inset=rad-sqrt(q);}
        if(inset<0)inset=0;
        double rx=x+inset,rw=w-2*inset;
        if(rw>0.5) {
            if(qn>=maxq)return -1;
            double t0=(yy-y)/h,t1=(yy+hh-y)/h;if(t1>1)t1=1;
            uint32_t a,b;
            if(dir==1){a=mix_color(c1,c2,(float)((rx-x)/w));b=mix_color(c1,c2,(float)((rx+rw-x)/w));}
            else {a=mix_color(c1,c2,(float)t0);b=mix_color(c1,c2,(float)t1);}
            grad_rect(v+qn*6,rx,yy,rw,hh,a,b,dir, (float)alpha_scale);
            qn++;
        }
        yy+=step;
    }
    return qn;
}
L3_EXPORT int l3_aa_lines_run(void *out,const float *lines,int start,int count,double cr,double cg,double cb,double ca) {
    if(!out || !lines || start<0 || count<=start)return 0;
    int used=0,vn=0;
    for(int i=start;i<count;++i) {
        const float *p=lines+i*4;
        double dx=p[2]-p[0],dy=p[3]-p[1];
        if(fabs(dy)<0.01 || fabs(dx)<0.01) break;
        vn=push_line((float*)out,vn,p[0],p[1],p[2],p[3],cr,cg,cb,ca);
        used++;
    }
    return used;
}
L3_EXPORT int l3_tri_fill(void *bodyOut,void *rimOut,const double *p,int blendOk,int grad,void *rimCountOut) {
    if(rimCountOut) *(int32_t*)rimCountOut=0;
    if(!bodyOut || !p) return 0;
    double x[3]={p[0],p[2],p[4]},y[3]={p[1],p[3],p[5]};
    double r[3]={p[6],p[10],p[14]},g[3]={p[7],p[11],p[15]},b[3]={p[8],p[12],p[16]},a[3]={p[9],p[13],p[17]};
    double la=hypot(x[2]-x[1],y[2]-y[1]),lb=hypot(x[0]-x[2],y[0]-y[2]),lc=hypot(x[1]-x[0],y[1]-y[0]);
    double per=la+lb+lc;if(per<=0)return 0;
    double ix=(la*x[0]+lb*x[1]+lc*x[2])/per,iy=(la*y[0]+lb*y[1]+lc*y[2])/per;
    double rin=fabs((x[1]-x[0])*(y[2]-y[0])-(x[2]-x[0])*(y[1]-y[0]))/per;
    int soft=blendOk && rin>0.75;
    double k=soft?(rin-0.5)/rin:1.0;
    double sx[3],sy[3];
    for(int i=0;i<3;++i){sx[i]=ix+(x[i]-ix)*k;sy[i]=iy+(y[i]-iy)*k;}
    L3Vertex *body=(L3Vertex*)bodyOut;
    for(int i=0;i<3;++i)setv(&body[i],(float)sx[i],(float)sy[i],(float)r[i],(float)g[i],(float)b[i],(float)a[i],0,0);
    if(!soft || !rimOut)return 3;
    int segPer=1;
    if(grad){double longest=fmax(la,fmax(lb,lc));segPer=clampi((int)(longest/6.0),4,24);}
    int vn=0;
    for(int edge=0;edge<3;++edge) {
        int j=(edge+1)%3;
        double dx=(sx[j]-sx[edge])/segPer,dy=(sy[j]-sy[edge])/segPer;
        double dr=(r[j]-r[edge])/segPer,dg=(g[j]-g[edge])/segPer,db=(b[j]-b[edge])/segPer,da=(a[j]-a[edge])/segPer;
        for(int i=0;i<segPer;++i){double tm=i+0.5;vn=push_line((float*)rimOut,vn,sx[edge]+dx*i,sy[edge]+dy*i,sx[edge]+dx*(i+1),sy[edge]+dy*(i+1),r[edge]+dr*tm,g[edge]+dg*tm,b[edge]+db*tm,a[edge]+da*tm);}
    }
    if(rimCountOut)*(int32_t*)rimCountOut=vn;
    return 3;
}
L3_EXPORT void l3_grad_rect_verts(void *out,double x,double y,double w,double h,uint32_t c1,uint32_t c2,int dir,double alpha_scale) {
    if(!out)return; grad_rect((L3Vertex*)out,x,y,w,h,c1,c2,dir,(float)alpha_scale);
}
L3_EXPORT int l3_clip_intersect(const int32_t *cur,const int32_t *rect,int32_t *out) {
    if(!cur || !rect || !out)return 0;
    int x0=cur[0]>rect[0]?cur[0]:rect[0],y0=cur[1]>rect[1]?cur[1]:rect[1];
    int x1=(cur[0]+cur[2])<(rect[0]+rect[2])?(cur[0]+cur[2]):(rect[0]+rect[2]);
    int y1=(cur[1]+cur[3])<(rect[1]+rect[3])?(cur[1]+cur[3]):(rect[1]+rect[3]);
    int w=x1-x0,h=y1-y0;if(w<0)w=0;if(h<0)h=0;
    out[0]=x0;out[1]=y0;out[2]=w;out[3]=h;
    return (x0!=cur[0] || y0!=cur[1] || w!=cur[2] || h!=cur[3])?1:0;
}
L3_EXPORT int l3_rr_fan_verts(void *out,double x,double y,double w,double h,double r,double cr,double cg,double cb,double ca) {
    if(!out || r<=0 || w<=0 || h<=0)return 0;
    if(r>w*0.5)r=w*0.5;if(r>h*0.5)r=h*0.5;
    int segs=16;if(r>32)segs=32;if(r>64)segs=48;
    double halfpi=1.57079633,fr=r+0.5;int vn=0;L3Vertex *v=(L3Vertex*)out;
    for(int ci=0;ci<4;++ci){
        double cx,cy,sa;
        if(ci==0){cx=x+r;cy=y+r;sa=2*halfpi;}
        else if(ci==1){cx=x+w-r;cy=y+r;sa=3*halfpi;}
        else if(ci==2){cx=x+w-r;cy=y+h-r;sa=0;}
        else {cx=x+r;cy=y+h-r;sa=halfpi;}
        double step=halfpi/segs;
        for(int i=0;i<segs;++i){
            double a1=sa+step*i,a2=sa+step*(i+1);
            setv(&v[vn],(float)cx,(float)cy,(float)cr,(float)cg,(float)cb,(float)ca,0,0);
            setv(&v[vn+1],(float)(cx+fr*cos(a1)),(float)(cy+fr*sin(a1)),(float)cr,(float)cg,(float)cb,(float)ca,0,0);
            setv(&v[vn+2],(float)(cx+fr*cos(a2)),(float)(cy+fr*sin(a2)),(float)cr,(float)cg,(float)cb,(float)ca,0,0);
            vn+=3;
        }
    }
    return vn;
}
L3_EXPORT int l3_rr_ring_pts(void *out,double x,double y,double w,double h,double r) {
    if(!out || r<=0 || w<=0 || h<=0)return 0;
    if(r>w*0.5)r=w*0.5;if(r>h*0.5)r=h*0.5;
    int segs=16;if(r>32)segs=32;if(r>64)segs=64;
    int pts=segs+1,total=4*pts+1;double halfpi=1.57079633;
    float *buf=(float*)out;
    for(int ci=0;ci<4;++ci){
        double cx,cy,sa;
        if(ci==0){cx=x+r;cy=y+r;sa=2*halfpi;}
        else if(ci==1){cx=x+w-r;cy=y+r;sa=3*halfpi;}
        else if(ci==2){cx=x+w-r;cy=y+h-r;sa=0;}
        else {cx=x+r;cy=y+h-r;sa=halfpi;}
        double step=halfpi/segs;
        for(int i=0;i<=segs;++i){double a=sa+step*i;int off=(ci*pts+i)*2;buf[off]=(float)(cx+r*cos(a));buf[off+1]=(float)(cy+r*sin(a));}
    }
    buf[4*pts*2]=(float)x;buf[4*pts*2+1]=(float)(y+r);
    return total;
}
L3_EXPORT int l3_leading_ws(const char *s,int n) {
    if(!s || n<=0)return 0;int i=0;while(i<n && (s[i]==' ' || s[i]=='\t'))i++;return i;
}
L3_EXPORT void *l3_cpw_new(void) { return calloc(0x110000,sizeof(double)); }
L3_EXPORT void l3_cpw_free(void *t) { free(t); }
L3_EXPORT double l3_cpw_get(void *t,int cp) { if(!t || cp<0 || cp>0x10FFFF)return 0.0;return ((double*)t)[cp]; }
L3_EXPORT void l3_cpw_set(void *t,int cp,double w) { if(t && cp>=0 && cp<=0x10FFFF)((double*)t)[cp]=w; }

static int utf8_next(const unsigned char *s,int n,int *pos,int *cp) {
    int i=*pos;if(i>=n)return 0;unsigned char c=s[i];
    if(c<0x80){*cp=c;*pos=i+1;return 1;}
    int need;uint32_t v;
    if((c&0xE0)==0xC0){need=2;v=c&0x1F;if(v<2)return -1;}
    else if((c&0xF0)==0xE0){need=3;v=c&0x0F;}
    else if((c&0xF8)==0xF0){need=4;v=c&0x07;if(v>4)return -1;}
    else return -1;
    if(i+need>n)return -1;
    for(int k=1;k<need;++k){unsigned char q=s[i+k];if((q&0xC0)!=0x80)return -1;v=(v<<6)|(q&0x3F);}
    if((need==3 && v<0x800)||(need==4 && v<0x10000)||v>0x10FFFF||(v>=0xD800&&v<=0xDFFF))return -1;
    *cp=(int)v;*pos=i+need;return 1;
}
L3_EXPORT int l3_wrap_line(const char *s,int n,const double *asciiW,void *cpw,double maxW,void *outBreaks,int outCap) {
    if(!s || n<0 || !asciiW || !outBreaks || outCap<=0)return -2;
    if(n==0)return 0;
    int *cps=(int*)malloc((size_t)n*sizeof(int));double *ws=(double*)malloc((size_t)n*sizeof(double));
    if(!cps || !ws){free(cps);free(ws);return -2;}
    int pos=0,count=0;
    while(pos<n){
        int cp=0,rc=utf8_next((const unsigned char*)s,n,&pos,&cp);
        if(rc<0){free(cps);free(ws);return -1;}
        if(rc==0)break;
        double w;
        if(cp<128){w=asciiW[cp];if(w<0){int e=-(cp+3);free(cps);free(ws);return e;}}
        else {w=cpw?((double*)cpw)[cp]:0.0;if(w<=0){int e=-(cp+1000);free(cps);free(ws);return e;}}
        cps[count]=cp;ws[count]=w;count++;
    }
    int *br=(int*)malloc((size_t)(count+1)*sizeof(int));if(!br){free(cps);free(ws);return -2;}
    int segs=0,start=0,i=0;double width=0;int lastSpace=-1;
    while(i<count){
        int cp=cps[i];
        if(cp=='\n' || cp=='\r'){br[segs++]=i+1;i++;start=i;width=0;lastSpace=-1;continue;}
        if(i>start && width+ws[i]>maxW){
            if(lastSpace>=start){br[segs++]=lastSpace+1;start=lastSpace+1;i=start;width=0;lastSpace=-1;continue;}
            br[segs++]=i;start=i;width=0;lastSpace=-1;continue;
        }
        width+=ws[i];
        if(cp==' ' || cp=='\t')lastSpace=i;
        i++;
    }
    if(start<count || segs==0)br[segs++]=count;
    if(segs>outCap){free(cps);free(ws);free(br);return -2;}
    int32_t *out=(int32_t*)outBreaks;for(int k=0;k<segs;++k)out[k]=br[k];
    free(cps);free(ws);free(br);return segs;
}

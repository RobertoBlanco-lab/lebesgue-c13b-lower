/*
 * busca_rb.c -- buscador de certificados para la cota inferior de la constante de Lebesgue (C_13b).
 *
 * Autor de esta versión: Roberto Blanco Gómez, con su motor matemático SyntheticMind (creado por él).
 * Claude: solo asistente.
 *
 * OBRA DERIVADA de c13b_search.c de Will Kirschenman (licencia MIT, Copyright (c) 2026 Will Kirschenman,
 * https://github.com/willk30/optimization-certificates, carpeta c13b-lower). Se conserva su núcleo
 * (testigos, aritmética de bolas, cota de Taylor, símplex) y el FORMATO del certificado, de modo que la
 * salida la comprueban sus verificadores sin modificar. Cambios nuestros:
 *   1. NIVELES: antes de usar todos los cuerpos se prueba el testigo de los L primeros (la envolvente de un
 *      subconjunto es menor o igual), y mientras un nivel bajo sea prometedor solo se parten sus coordenadas.
 *   2. TRABAJOS REANUDABLES: la caja raíz se parte en 2^TOPL trabajos (solo en las coordenadas de los dos
 *      primeros cuerpos); cada trabajo acabado se guarda en disco; se puede parar y seguir, o muestrear.
 *   3. Órdenes: trabaja (con tope de tiempo), estado, une.
 * Este programa NO es de confianza: solo propone cajas, testigos y pesos; todo lo comprueban los verificadores.
 *
 * --- cabecera original ---
 * c13b_search.c -- branch-and-bound search producing a certificate for a lower bound on
 * area(conv(D u B_{n1}' u ... u B_{nk}')) over all placements, where D is the disc of
 * radius 1/2 at the origin and B_n is the regular Reuleaux n-gon of width 1.
 * This program is UNTRUSTED: it only proposes boxes, witnesses and weights. All claims are
 * re-checked by the independent verifiers in ../verify.
 *
 * usage: c13b_search BODIES KG TAU TEXCL TOPL NTHREADS OUTFILE [MARGIN]
 *   e.g.  c13b_search 3,5,7 64 0.836 0.25 12 28 cert.bin 2e-7
 */
#include <math.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <pthread.h>
#include <time.h>
#include <dirent.h>
#include <unistd.h>

#define MAXB 6
#define MAXP 16
#define MAXPTS 8192
#define MD 65536
#define NCOARSE 1024
#define MAXW 24

static int NB, BN[MAXB], PIDX[MAXB][3], NP, KG;
static double TAU, TSEARCH, TEXCL;
static double DLO[MAXP], DHI[MAXP];

typedef struct { int body; double qx, qy; } BPt;
static BPt bpts[MAXPTS]; static int nbpts;
static double Rn(int n){ return 1.0/(2*cos(M_PI/(2.0*n))); }
static void body_point(int n, int id, double *x, double *y){
  double R=Rn(n);
  if(id<n){ *x=R*cos(2*M_PI*id/n); *y=R*sin(2*M_PI*id/n); return; }
  int j=(id-n)/(KG-1), g=(id-n)%(KG-1)+1;
  double th=2*M_PI*j/n, be=th+M_PI-M_PI/(2.0*n)+g*M_PI/(n*(double)KG);
  *x=R*cos(th)+cos(be); *y=R*sin(th)+sin(be);
}
typedef struct { double x,y; int idx; } HP;
static int cmpHP(const void*a,const void*b){const HP*p=a,*q=b; if(p->x!=q->x) return p->x<q->x?-1:1; if(p->y!=q->y) return p->y<q->y?-1:1; return 0;}
static HP disk_sorted[NCOARSE];
static void setup(int nb, const int *ns){
  NB=nb; NP=0; nbpts=0;
  for(int b=0;b<nb;b++){ BN[b]=ns[b]; PIDX[b][0]=NP++; PIDX[b][1]=NP++; PIDX[b][2]= b==0? -1: NP++;
    for(int id=0;id<ns[b]*KG;id++){ BPt p; p.body=b; body_point(ns[b],id,&p.qx,&p.qy); bpts[nbpts++]=p; } }
  for(int q=0;q<NCOARSE;q++){ double a=2*M_PI*q/NCOARSE; disk_sorted[q].x=0.5*cos(a); disk_sorted[q].y=0.5*sin(a); disk_sorted[q].idx=-1-q; }
  qsort(disk_sorted,NCOARSE,sizeof(HP),cmpHP);
}
static void place(const double *p, int b, double qx, double qy, double *X, double *Y){
  double ph = PIDX[b][2]>=0? p[PIDX[b][2]]:0.0, c=cos(ph), s=sin(ph);
  *X=p[PIDX[b][0]]+c*qx-s*qy; *Y=p[PIDX[b][1]]+s*qx+c*qy;
}
typedef struct { int type, pt, a, m; } Item;
typedef struct { int n; Item it[1024]; } Witness;
static double cross(double ax,double ay,double bx,double by){return ax*by-ay*bx;}
static __thread unsigned char BANNED[MAXPTS];
static __thread int NIVEL;            /* cuerpos 0..NIVEL-1 permitidos en los testigos */
static void veta_nivel(void){ for(int i=0;i<nbpts;i++) BANNED[i]= bpts[i].body>=NIVEL; }
static double PHI=6.0;                /* un nivel es prometedor si su pérdida <= PHI * su sobrante */
static double SUELO=0.02;             /* ... y la caja no es ya estrecha en las coordenadas del nivel (si lo es, sube de nivel) */
static double SOBRA_MIN=2e-6;         /* ... y su sobrante no es despreciable (evita perseguir la frontera del nivel) */
static __thread volatile int HONDO;   /* el trabajo pasó de la profundidad máxima: se repite sin niveles */
static __thread int SIN_NIVELES;
static __thread long TOPE_NODOS_T;    /* tope de nodos del trabajo en curso (0 = sin tope) */
static __thread volatile int GRANDE;  /* el trabajo pasó del tope: se parte en 32 trabajos hijos */      /* repetición de un trabajo con el método original (todos los cuerpos) */
static __thread volatile int ABORTA;  /* se acabó el tiempo: abandonar el trabajo en curso */
static double LIMITE;                 /* instante límite (segundos de reloj) */
static long T0W;                      /* hora de arranque (segundos de reloj), para el nombre de los paquetes */
static double ahora(void){ struct timespec t; clock_gettime(CLOCK_MONOTONIC,&t); return t.tv_sec+1e-9*t.tv_nsec; }
/* hull of (disc) u (unbanned body grid points) at configuration p, as witness */
static void witness_at(const double *p, Witness *W){
  static __thread HP pts[MAXPTS+NCOARSE], merged[MAXPTS+NCOARSE], hull[2*(MAXPTS+NCOARSE)];
  int np=0;
  for(int i=0;i<nbpts;i++){ if(BANNED[i]) continue; double X,Y; place(p,bpts[i].body,bpts[i].qx,bpts[i].qy,&X,&Y);
    if(X*X+Y*Y>0.25*(1+1e-12)){ pts[np].x=X; pts[np].y=Y; pts[np].idx=i; np++; } }
  qsort(pts,np,sizeof(HP),cmpHP);
  int i1=0,i2=0,m=0;
  while(i1<np||i2<NCOARSE){ if(i2>=NCOARSE || (i1<np && cmpHP(&pts[i1],&disk_sorted[i2])<0)) merged[m++]=pts[i1++]; else merged[m++]=disk_sorted[i2++]; }
  int k=0;
  for(int i=0;i<m;i++){ while(k>=2 && cross(hull[k-1].x-hull[k-2].x,hull[k-1].y-hull[k-2].y,merged[i].x-hull[k-2].x,merged[i].y-hull[k-2].y)<=0) k--; hull[k++]=merged[i]; }
  for(int i=m-2,t=k+1;i>=0;i--){ while(k>=t && cross(hull[k-1].x-hull[k-2].x,hull[k-1].y-hull[k-2].y,merged[i].x-hull[k-2].x,merged[i].y-hull[k-2].y)<=0) k--; hull[k++]=merged[i]; }
  k--;
  int start=-1; for(int i=0;i<k;i++) if(hull[i].idx>=0){start=i;break;}
  W->n=0;
  if(start<0){ W->it[0].type=1; W->it[0].a=0; W->it[0].m=MD-1; W->n=1; return; }
  for(int s=0;s<k;s++){
    HP *h=&hull[(start+s)%k];
    if(h->idx>=0){ Item it={0,h->idx,0,0}; W->it[W->n++]=it; }
    else { int e=s; while(e+1<k && hull[(start+e+1)%k].idx<0) e++;
      HP *prev=&hull[(start+s-1+k)%k], *next=&hull[(start+e+1)%k];
      double a1=atan2(prev->y,prev->x)+acos(0.5/hypot(prev->x,prev->y));
      double a2=atan2(next->y,next->x)-acos(0.5/hypot(next->x,next->y));
      double ia=floor(a1*MD/(2*M_PI)+0.5), ib=floor(a2*MD/(2*M_PI)+0.5);
      long mm=(long)(ib-ia); mm%=MD; if(mm<0) mm+=MD; long a=(long)ia%MD; if(a<0) a+=MD;
      if(mm<=MD/2+MD/4){ Item it={1,0,(int)a,(int)mm}; W->it[W->n++]=it; }
      s=e; }
  }
}
/* ---------- ball arithmetic (double, mirrors verifier semantics) ---------- */
typedef struct { double x,y,r; } V2;
typedef struct { double c,r; } S1;
static inline S1 crs(V2 a, V2 b){ S1 s; s.c=a.x*b.y-a.y*b.x; s.r=hypot(a.x,a.y)*b.r+hypot(b.x,b.y)*a.r+a.r*b.r; return s; }
typedef struct { int body, np, pk[3]; double qx,qy; V2 X, D[3], DD; } Vert;
typedef struct { double F, g[MAXP]; S1 H[MAXP][MAXP]; double mincross; } Taylor;
static void vert_moving(Vert *v, const double *c, const double *h, int b, double qx, double qy){
  int kp=PIDX[b][2]; double ph= kp>=0? c[kp]:0, hp= kp>=0? h[kp]:0;
  double hxy=hypot(h[PIDX[b][0]],h[PIDX[b][1]]), co=cos(ph), si=sin(ph), qn=hypot(qx,qy);
  double rx=co*qx-si*qy, ry=si*qx+co*qy;
  v->body=b; v->qx=qx; v->qy=qy; v->np= kp>=0?3:2; v->pk[0]=PIDX[b][0]; v->pk[1]=PIDX[b][1]; v->pk[2]=kp;
  v->X=(V2){c[PIDX[b][0]]+rx, c[PIDX[b][1]]+ry, hxy+qn*hp};
  v->D[0]=(V2){1,0,0}; v->D[1]=(V2){0,1,0};
  if(kp>=0){ v->D[2]=(V2){-ry,rx,qn*hp}; v->DD=(V2){-rx,-ry,qn*hp}; }
}
static void vert_fixed(Vert *v, int a){ double t=2*M_PI*(a%MD)/MD; v->body=-1; v->np=0; v->X=(V2){0.5*cos(t),0.5*sin(t),0}; }
static void Hadd(Taylor *T,int k,int l,S1 s){ T->H[k][l].c+=s.c; T->H[k][l].r+=s.r; if(k!=l){ T->H[l][k].c+=s.c; T->H[l][k].r+=s.r; } }
static void edge_same(Taylor *T, const Vert *a, const Vert *b, const double *c, const double *h){
  int B=a->body, kx=PIDX[B][0], ky=PIDX[B][1], kp=PIDX[B][2];
  double wx=b->qx-a->qx, wy=b->qy-a->qy, wn=hypot(wx,wy), ph= kp>=0? c[kp]:0, hp= kp>=0? h[kp]:0;
  double co=cos(ph), si=sin(ph), rx=co*wx-si*wy, ry=si*wx+co*wy, tx=c[kx], ty=c[ky];
  double axb=a->qx*b->qy-a->qy*b->qx;
  V2 tB={tx,ty,hypot(h[kx],h[ky])}, RwB={rx,ry,wn*hp};
  T->F+=0.5*(axb+tx*ry-ty*rx);
  S1 cr=crs(tB,RwB); double lo=axb+cr.c-cr.r; if(lo<T->mincross) T->mincross=lo;
  T->g[kx]+=0.5*ry; T->g[ky]-=0.5*rx;
  if(kp>=0){ T->g[kp]+=0.5*(tx*rx+ty*ry);
    Hadd(T,kx,kp,(S1){0.5*rx,0.5*wn*hp}); Hadd(T,ky,kp,(S1){0.5*ry,0.5*wn*hp});
    S1 s3=crs(tB,RwB); Hadd(T,kp,kp,(S1){-0.5*s3.c,0.5*s3.r}); }
}
static void edge(Taylor *T, const Vert *a, const Vert *b, const double *c, const double *h){
  if(a->body>=0 && a->body==b->body){ edge_same(T,a,b,c,h); return; }
  T->F+=0.5*(a->X.x*b->X.y-a->X.y*b->X.x);
  S1 cr=crs(a->X,b->X); double lo=cr.c-cr.r; if(lo<T->mincross) T->mincross=lo;
  for(int i=0;i<a->np;i++){ V2 d=a->D[i]; T->g[a->pk[i]]+=0.5*(d.x*b->X.y-d.y*b->X.x); }
  for(int i=0;i<b->np;i++){ V2 d=b->D[i]; T->g[b->pk[i]]+=0.5*(a->X.x*d.y-a->X.y*d.x); }
  if(a->np==3){ S1 s=crs(a->DD,b->X); Hadd(T,a->pk[2],a->pk[2],(S1){0.5*s.c,0.5*s.r}); }
  if(b->np==3){ S1 s=crs(a->X,b->DD); Hadd(T,b->pk[2],b->pk[2],(S1){0.5*s.c,0.5*s.r}); }
  for(int i=0;i<a->np;i++) for(int j=0;j<b->np;j++){ S1 s=crs(a->D[i],b->D[j]); Hadd(T,a->pk[i],b->pk[j],(S1){0.5*s.c,0.5*s.r}); }
}
static void taylor_of(const double *c, const double *h, const Witness *W, Taylor *T){
  static __thread Vert vs[2100]; static __thread int isrun[2100]; int nv=0; double runA=0;
  for(int i=0;i<W->n;i++){ const Item *it=&W->it[i];
    if(it->type==0){ vert_moving(&vs[nv],c,h,bpts[it->pt].body,bpts[it->pt].qx,bpts[it->pt].qy); isrun[nv++]=0; }
    else { vert_fixed(&vs[nv],it->a); isrun[nv++]=1; vert_fixed(&vs[nv],it->a+it->m); isrun[nv++]=0; runA+=it->m*sin(2*M_PI/MD)/8; } }
  memset(T,0,sizeof *T); T->mincross=1e9;
  for(int i=0;i<nv;i++){ if(isrun[i]) continue; edge(T,&vs[i],&vs[(i+1)%nv],c,h); }
  T->F+=runA;
}
static double taylor_lb(const Taylor *T, const double *h, double *loss){
  double L=T->F;
  for(int k=0;k<NP;k++){ double hk=h[k], G=fabs(T->g[k]), a=0.5*(T->H[k][k].c-T->H[k][k].r), m;
    if(a<=0 || G>=2*a*hk) m=-G*hk+a*hk*hk; else m=-G*G/(4*a);
    L+=m; loss[k]=-m; }
  for(int k=0;k<NP;k++) for(int l=0;l<NP;l++) if(k!=l){ double v=0.5*(fabs(T->H[k][l].c)+T->H[k][l].r)*h[k]*h[l]; L-=v; loss[k]+=v; }
  return L;
}
/* star check: returns number of offending point indices written to bad; -1 if irreparable */
static int witness_check(const double *c, const double *h, const Witness *W, int *bad){
  Taylor T; static __thread Vert vs[2100]; int isrun[2100], ptof[2100]; int nv=0, nb=0;
  for(int i=0;i<W->n;i++){ const Item *it=&W->it[i];
    if(it->type==0){ vert_moving(&vs[nv],c,h,bpts[it->pt].body,bpts[it->pt].qx,bpts[it->pt].qy); isrun[nv]=0; ptof[nv++]=it->pt; }
    else { vert_fixed(&vs[nv],it->a); isrun[nv]=1; ptof[nv++]=-1; vert_fixed(&vs[nv],it->a+it->m); isrun[nv]=0; ptof[nv++]=-1; } }
  double S=0; long runs=0, nobt=0; for(int i=0;i<W->n;i++) if(W->it[i].type==1) runs+=W->it[i].m;
  for(int i=0;i<nv;i++){ if(isrun[i]) continue; int j=(i+1)%nv;
    double cx=vs[i].X.x*vs[j].X.y-vs[i].X.y*vs[j].X.x, dt=vs[i].X.x*vs[j].X.x+vs[i].X.y*vs[j].X.y;
    if(dt>1e-12) S+=cx/(hypot(vs[i].X.x,vs[i].X.y)*hypot(vs[j].X.x,vs[j].X.y)); else nobt++;
    memset(&T,0,sizeof T); T.mincross=1e9; edge(&T,&vs[i],&vs[j],c,h);
    if(T.mincross<=1e-12){ int a=ptof[i], b=ptof[j];
      if(a<0 && b<0) return -1;
      bad[nb++] = a<0? b : b<0? a : (vs[i].X.x*vs[i].X.x+vs[i].X.y*vs[i].X.y < vs[j].X.x*vs[j].X.x+vs[j].X.y*vs[j].X.y ? a : b); } }
  if(nb==0 && !(S/4+0.5*nobt+(double)runs/MD < 2-1e-9)) return -1;
  return nb;
}
static int witness_valid(const double *p, const double *c, const double *h, Witness *W){
  veta_nivel(); int bad[2100];
  for(int iter=0;iter<300;iter++){ witness_at(p,W); int nb=witness_check(c,h,W,bad); if(nb==0) return 1; if(nb<0) return 0; BANNED[bad[0]]=1; }
  return 0;
}
/* ---------- tiny simplex: max c.x s.t. A x <= b (b>=0), x>=0 ---------- */
static int simplex(int m, int n, double *A, double *b, double *c, double *x){
  int N=n+m; static __thread double T[64][160]; static __thread int basis[64];
  if(m>63||N+1>159) return -1;
  for(int i=0;i<m;i++){ for(int j=0;j<n;j++) T[i][j]=A[i*n+j]; for(int j=0;j<m;j++) T[i][n+j]=(i==j); T[i][N]=b[i]; basis[i]=n+i; }
  for(int j=0;j<n;j++) T[m][j]=-c[j]; for(int j=n;j<=N;j++) T[m][j]=0;
  for(int it=0;it<2000;it++){
    int e=-1; for(int j=0;j<N;j++) if(T[m][j]<-1e-14){e=j;break;}
    if(e<0) break;
    int l=-1; double best=1e300; for(int i=0;i<m;i++) if(T[i][e]>1e-14){ double r=T[i][N]/T[i][e]; if(r<best-1e-15||(r<best+1e-15&&l>=0&&basis[i]<basis[l])){best=r;l=i;} }
    if(l<0) return -2;
    double pv=T[l][e]; for(int j=0;j<=N;j++) T[l][j]/=pv;
    for(int i=0;i<=m;i++) if(i!=l && T[i][e]!=0){ double f=T[i][e]; for(int j=0;j<=N;j++) T[i][j]-=f*T[l][j]; }
    basis[l]=e; }
  for(int j=0;j<n;j++) x[j]=0; for(int i=0;i<m;i++) if(basis[i]<n) x[basis[i]]=T[i][N];
  return 0;
}
/* combined bound with weights lam (sum<=1, >=0) */
static double combo_eval(const double *h, int nw, Taylor *Ts, const double *lam, double *loss){
  static __thread Taylor C; memset(&C,0,sizeof C);
  for(int j=0;j<nw;j++){ double w=lam[j]; if(w<=0) continue; C.F+=w*Ts[j].F;
    for(int k=0;k<NP;k++){ C.g[k]+=w*Ts[j].g[k]; for(int l=0;l<NP;l++){ C.H[k][l].c+=w*Ts[j].H[k][l].c; C.H[k][l].r+=w*Ts[j].H[k][l].r; } } }
  return taylor_lb(&C,h,loss);
}
static void choose_lambda(const double *h, int nw, Taylor *Ts, double *lam){
  int d=NP, m=2*d+1, n=nw+d; double A[64*80], b[64], cc[80], x[80];
  memset(A,0,sizeof(double)*m*n);
  for(int k=0;k<d;k++){ for(int j=0;j<nw;j++){ A[(2*k)*n+j]=Ts[j].g[k]*h[k]; A[(2*k+1)*n+j]=-Ts[j].g[k]*h[k]; } A[(2*k)*n+nw+k]=-1; A[(2*k+1)*n+nw+k]=-1; b[2*k]=b[2*k+1]=0; }
  for(int j=0;j<nw;j++) A[(2*d)*n+j]=1; b[2*d]=1;
  for(int j=0;j<nw;j++){ double Q=0; for(int k=0;k<d;k++) for(int l=0;l<d;l++) Q+=0.5*(fabs(Ts[j].H[k][l].c)+Ts[j].H[k][l].r)*h[k]*h[l]; cc[j]=Ts[j].F-Q-TSEARCH; }
  for(int k=0;k<d;k++) cc[nw+k]=-1;
  int st=simplex(m,n,A,b,cc,x); double s=0;
  for(int j=0;j<nw;j++){ if(!(x[j]>0)) x[j]=0; s+=x[j]; }
  if(st!=0 || s<1e-9){ int bj=0; for(int j=0;j<nw;j++) if(cc[j]>cc[bj]) bj=j; for(int j=0;j<nw;j++) lam[j]=(j==bj); return; }
  /* quantize to dyadic with sum <= 1 */
  for(int j=0;j<nw;j++){ double v=x[j]/s; lam[j]=ldexp(floor(ldexp(v,40)),-40); }
}
/* ---------- branch and bound ---------- */
typedef struct { uint8_t *buf; size_t n, cap; long leaves, nodes, excl, combo, pornivel[MAXB+1]; double minL; int maxdepth; } Out;
static void put(Out *o, const void *p, size_t k){ if(o->n+k>o->cap){ o->cap=(o->cap+k)*2+1024; o->buf=realloc(o->buf,o->cap);} memcpy(o->buf+o->n,p,k); o->n+=k; }
static void put_witness(Out *o, double lam, const Witness *W){
  put(o,&lam,8); uint16_t n=W->n; put(o,&n,2);
  for(int i=0;i<W->n;i++){ int32_t v; if(W->it[i].type==0){ v=W->it[i].pt; put(o,&v,4);} else { v=-1-W->it[i].a; put(o,&v,4); v=W->it[i].m; put(o,&v,4);} }
}
static int excluded(const double *c, const double *h){
  for(int b=0;b<NB;b++){ double mx=fabs(c[PIDX[b][0]])-h[PIDX[b][0]], my=fabs(c[PIDX[b][1]])-h[PIDX[b][1]]; if(mx<0) mx=0; if(my<0) my=0;
    if(mx*mx+my*my >= TEXCL*TEXCL) return 1; }
  return 0;
}
static double ALPHA=0.7, COMBO_WIN=0.003;
/* intenta cerrar la caja con los cuerpos 0..lev-1. Devuelve 1 si escribió una hoja. Si no, deja en lossU la pérdida
   por coordenada del testigo del centro, en *sobra su sobrante (F - objetivo) y en *pierde su pérdida total. */
static int prueba_nivel(const double *c, const double *h, int lev, Out *o, double *lossU, double *sobra, double *pierde){
  static __thread Witness WW[MAXW]; static __thread Taylor Ts[MAXW];
  double loss[MAXP];
  NIVEL=lev;
  veta_nivel(); witness_at(c,&WW[0]);
  { Taylor T0; taylor_of(c,h,&WW[0],&T0); double LU=taylor_lb(&T0,h,lossU); *sobra=T0.F-TSEARCH; *pierde=T0.F-LU; }
  if(*sobra<=0) return 0;
  int v0=witness_valid(c,c,h,&WW[0]); double L=-1;
  if(v0){ taylor_of(c,h,&WW[0],&Ts[0]); L=taylor_lb(&Ts[0],h,loss); }
  if(v0 && L>TSEARCH){ uint8_t t=255; put(o,&t,1); uint8_t one=1; put(o,&one,1); put_witness(o,1.0,&WW[0]); o->leaves++; o->pornivel[lev]++; if(L<o->minL) o->minL=L; return 1; }
  if(L>TSEARCH-COMBO_WIN || !v0){
    int nw=0; if(v0) nw=1;
    for(int k=0;k<NP;k++){ if(h[k]==0) continue; int usado=0; for(int b=0;b<lev;b++) for(int q=0;q<3;q++) if(PIDX[b][q]==k) usado=1; if(!usado) continue;
      for(int sg=-1;sg<=1;sg+=2){ double c2[MAXP]; memcpy(c2,c,sizeof(double)*NP); c2[k]+=sg*ALPHA*h[k];
      if(nw>=MAXW) break;
      if(!witness_valid(c2,c,h,&WW[nw])) continue;
      int dup=0; for(int q=0;q<nw;q++) if(WW[q].n==WW[nw].n && !memcmp(WW[q].it,WW[nw].it,sizeof(Item)*WW[nw].n)){dup=1;break;}
      if(!dup){ taylor_of(c,h,&WW[nw],&Ts[nw]); nw++; } } }
    if(nw>0){ double lam[MAXW]; choose_lambda(h,nw,Ts,lam); double loss2[MAXP]; double L2=combo_eval(h,nw,Ts,lam,loss2);
      if(L2>TSEARCH){ uint8_t t=255; put(o,&t,1); uint8_t cnt=0; for(int j=0;j<nw;j++) if(lam[j]>0) cnt++; put(o,&cnt,1);
        for(int j=0;j<nw;j++) if(lam[j]>0) put_witness(o,lam[j],&WW[j]);
        o->leaves++; o->combo++; o->pornivel[lev]++; if(L2<o->minL) o->minL=L2; return 1; }
      if(L2>L){ *pierde = (*sobra+TSEARCH) - L2; } }
  }
  return 0;
}
static int NIVEL_MIN=1, TRAZA=0;
static void rec(const double *c, const double *h, int depth, Out *o){
  if(ABORTA) return;
  o->nodes++; if(depth>o->maxdepth) o->maxdepth=depth;
  if((o->nodes&63)==0 && ahora()>LIMITE){ ABORTA=1; return; }
  if(TOPE_NODOS_T>0 && o->nodes>TOPE_NODOS_T){ GRANDE=1; ABORTA=1; return; }
  if(TRAZA && (o->nodes%TRAZA)==0){ fprintf(stderr,"  nodos %ld hojas %ld prof %d niveles", o->nodes, o->leaves, depth); for(int q=1;q<=NB;q++) fprintf(stderr," %ld",o->pornivel[q]); fprintf(stderr," | h:"); for(int q=0;q<NP;q++) fprintf(stderr," %.1e",h[q]); fprintf(stderr,"\n"); }
  if(excluded(c,h)){ uint8_t t=254; put(o,&t,1); o->leaves++; o->excl++; return; }
  double lossU[MAXP], lossSel[MAXP]; int haysel=0;
  for(int lev= SIN_NIVELES? NB: NIVEL_MIN; lev<=NB; lev++){
    double sobra, pierde;
    if(prueba_nivel(c,h,lev,o,lossU,&sobra,&pierde)) return;
    if(sobra<=0) continue;
    memcpy(lossSel,lossU,sizeof(double)*NP); haysel=1;
    double ancho=0; for(int b=0;b<lev;b++) for(int q=0;q<3;q++){ int kk=PIDX[b][q]; if(kk<0) continue; double w=2*h[kk]*(q==2?0.5:1.0); if(w>ancho) ancho=w; }
    if(lev<NB && pierde<=PHI*sobra && sobra>SOBRA_MIN && ancho>SUELO) break;   /* nivel prometedor: se parte en sus coordenadas */
  }
  if(!haysel){ NIVEL=NB; veta_nivel(); static __thread Witness W0; witness_at(c,&W0); Taylor T0; taylor_of(c,h,&W0,&T0); taylor_lb(&T0,h,lossSel); }
  if(depth>140){ HONDO=1; ABORTA=1; return; }
  int k=0; for(int i=1;i<NP;i++) if(lossSel[i]>lossSel[k]) k=i;
  uint8_t t=(uint8_t)k; put(o,&t,1);
  double c2[MAXP], h2[MAXP]; memcpy(c2,c,sizeof(double)*NP); memcpy(h2,h,sizeof(double)*NP);
  h2[k]=h[k]/2; c2[k]=c[k]-h2[k]; rec(c2,h2,depth+1,o); c2[k]=c[k]+h2[k]; rec(c2,h2,depth+1,o);
}
typedef struct { double c[MAXP], h[MAXP]; } Job;
/* TRABAJOS EN TRES ESCALONES. Un trabajo es una caja obtenida con LV cortes por el medio que recorren las NTOP primeras
   coordenadas (LV = TOPL, TOPL+5 o TOPL+10); el bit l de su índice dice qué mitad se toma en el corte l. Un trabajo que
   pasa de TOPE_NODOS nodos se abandona y se sustituye por sus 32 hijos del escalón siguiente (salvo en el último). */
#define NESC 3
static int TOPL, NTOP, LEVS[NESC];
static long TOPE_NODOS=4000;
static int coord_top(int level){ return level%NTOP; }
static void job_box(int lv, long j, Job *J){
  double lo[MAXP],hi[MAXP]; memcpy(lo,DLO,sizeof lo); memcpy(hi,DHI,sizeof hi);
  for(int l=0;l<lv;l++){ int k=coord_top(l); double mid=(lo[k]+hi[k])/2; if((j>>l)&1) lo[k]=mid; else hi[k]=mid; }
  for(int k=0;k<NP;k++){ J->c[k]=(lo[k]+hi[k])/2; J->h[k]=(hi[k]-lo[k])/2; }
}
/* registro en disco (nbytes = -1: marca de trabajo partido en hijos) */
typedef struct { int32_t esc, reservado; int64_t j, nbytes; long leaves, nodes, excl, combo, pornivel[MAXB+1]; double minL; int maxdepth; double seg; } Reg;
static char DIRSAL[512];
static unsigned char *EST[NESC];       /* 0 pendiente, 1 hecho, 2 partido */
static Reg *REGS[NESC]; static uint8_t **BUFS[NESC];
static pthread_mutex_t mu=PTHREAD_MUTEX_INITIALIZER;
typedef struct { int esc; long j; } Id;
static Id *COLA; static long ncola, capcola; static int activos;
static long ndone, npartidos, totleaves, totnodes; static double T0G;
static void encola(int esc, long j){ if(ncola>=capcola){ capcola=capcola*2+1024; COLA=realloc(COLA,sizeof(Id)*capcola); } COLA[ncola].esc=esc; COLA[ncola].j=j; ncola++; }
static void lee_paquetes(int cargar){
  DIR *d=opendir(DIRSAL); if(!d) return; struct dirent *e;
  while((e=readdir(d))){ if(strncmp(e->d_name,"paq_",4)) continue; char p[800]; snprintf(p,sizeof p,"%s/%s",DIRSAL,e->d_name);
    FILE *f=fopen(p,"rb"); if(!f) continue; Reg r;
    while(fread(&r,sizeof r,1,f)==1){ if(r.esc<0||r.esc>=NESC||r.j<0||r.j>=(1L<<LEVS[r.esc])) break;
      if(r.nbytes==-1){ if(EST[r.esc][r.j]==0) EST[r.esc][r.j]=2; continue; }
      if(r.nbytes<0) break;
      uint8_t *b=malloc(r.nbytes?r.nbytes:1);
      if(fread(b,1,r.nbytes,f)!=(size_t)r.nbytes){ free(b); break; }       /* registro truncado: se ignora */
      if(EST[r.esc][r.j]!=1){ EST[r.esc][r.j]=1; if(REGS[r.esc]) REGS[r.esc][r.j]=r; if(cargar){ BUFS[r.esc][r.j]=b; b=NULL; } }
      free(b); }
    fclose(f); }
  closedir(d);
}
/* recorre el árbol de trabajos: f(esc, j) para cada trabajo que no está partido */
static void recorre(int esc, long j, void (*f)(int,long)){
  if(EST[esc][j]==2 && esc+1<NESC){ for(long c=0;c<32;c++) recorre(esc+1, j|(c<<LEVS[esc]), f); return; }
  f(esc,j);
}
static void pendiente(int esc, long j){ if(EST[esc][j]==0) encola(esc,j); }
static void *worker(void *arg){
  long id=(long)arg; char p[800]; snprintf(p,sizeof p,"%s/paq_%d_%ld_%ld.dat",DIRSAL,(int)getpid(),T0W,id);   /* pid + hora de arranque: nunca se reabre un paquete viejo */
  FILE *f=fopen(p,"ab"); if(!f){ perror("paquete"); return NULL; }
  for(;;){
    pthread_mutex_lock(&mu);
    if(ncola==0){ int quedan=activos; pthread_mutex_unlock(&mu); if(quedan==0) break; usleep(20000); if(ahora()>LIMITE) break; continue; }
    Id t=COLA[--ncola]; activos++; pthread_mutex_unlock(&mu);
    if(ahora()>LIMITE-25){ pthread_mutex_lock(&mu); activos--; pthread_mutex_unlock(&mu); break; }   /* no empezar trabajos al final del tramo */
    Job J; job_box(LEVS[t.esc],t.j,&J); Out o; memset(&o,0,sizeof o); o.minL=1e9; ABORTA=0; HONDO=0; GRANDE=0; SIN_NIVELES=0; double t0=ahora();
    TOPE_NODOS_T= t.esc+1<NESC? TOPE_NODOS: 0;
    if(TRAZA) fprintf(stderr,"trabajo %d/%ld\n",t.esc,t.j);
    rec(J.c,J.h,0,&o);
    if(ABORTA && HONDO){                 /* PARADA: profundidad excesiva con niveles -> se repite el trabajo sin niveles */
      fprintf(stderr,"PARADA trabajo %d/%ld: profundidad excesiva con niveles; se repite sin niveles\n",t.esc,t.j);
      free(o.buf); memset(&o,0,sizeof o); o.minL=1e9; ABORTA=0; HONDO=0; GRANDE=0; SIN_NIVELES=1; rec(J.c,J.h,0,&o); SIN_NIVELES=0;
      if(ABORTA && HONDO){ fprintf(stderr,"PARADA trabajo %d/%ld: profundidad excesiva también sin niveles; queda pendiente\n",t.esc,t.j);
        free(o.buf); pthread_mutex_lock(&mu); activos--; pthread_mutex_unlock(&mu); continue; } }
    if(ABORTA && GRANDE){                /* trabajo grande: marca de partido y 32 hijos a la cola */
      free(o.buf); Reg r; memset(&r,0,sizeof r); r.esc=t.esc; r.j=t.j; r.nbytes=-1;
      fwrite(&r,sizeof r,1,f); fflush(f); fsync(fileno(f));
      pthread_mutex_lock(&mu); EST[t.esc][t.j]=2; npartidos++; for(long c=0;c<32;c++) encola(t.esc+1, t.j|(c<<LEVS[t.esc])); activos--; pthread_mutex_unlock(&mu);
      continue; }
    if(ABORTA){ if(TRAZA) fprintf(stderr,"trabajo %d/%ld cortado por tiempo: nodos %ld hojas %ld\n",t.esc,t.j,o.nodes,o.leaves);
      free(o.buf); pthread_mutex_lock(&mu); activos--; pthread_mutex_unlock(&mu); break; }
    Reg r; memset(&r,0,sizeof r); r.esc=t.esc; r.j=t.j; r.nbytes=o.n; r.leaves=o.leaves; r.nodes=o.nodes; r.excl=o.excl; r.combo=o.combo; memcpy(r.pornivel,o.pornivel,sizeof r.pornivel);
    r.minL=o.minL; r.maxdepth=o.maxdepth; r.seg=ahora()-t0;
    fwrite(&r,sizeof r,1,f); fwrite(o.buf,1,o.n,f); fflush(f); fsync(fileno(f)); free(o.buf);
    pthread_mutex_lock(&mu); EST[t.esc][t.j]=1; ndone++; totleaves+=r.leaves; totnodes+=r.nodes; activos--; pthread_mutex_unlock(&mu); }
  fclose(f); return NULL;
}
static FILE *OF;
static void emit(int level, long j){
  for(int e=0;e<NESC;e++) if(level==LEVS[e]){ if(EST[e][j]==1){ fwrite(BUFS[e][j],1,REGS[e][j].nbytes,OF); return; } break; }
  uint8_t t=(uint8_t)coord_top(level); fwrite(&t,1,1,OF);
  emit(level+1,j); emit(level+1,j|(1L<<level));
}
/* acumuladores para estado y une */
static long A_hechos, A_pend, A_L, A_N, A_E, A_C, A_pn[MAXB+1], A_mxl, A_nint; static size_t A_B; static double A_seg, A_mL=1e9, A_mx, A_volh; static int A_md;
static void acumula(int esc, long j){
  if(EST[esc][j]!=1){ A_pend++; return; }
  Reg *r=&REGS[esc][j]; A_hechos++; A_L+=r->leaves; A_N+=r->nodes; A_E+=r->excl; A_C+=r->combo; A_B+=r->nbytes; A_seg+=r->seg; A_volh+=ldexp(1.0,-LEVS[esc]);
  if(r->minL<A_mL) A_mL=r->minL; if(r->seg>A_mx) A_mx=r->seg; if(r->leaves>A_mxl) A_mxl=r->leaves; if(r->maxdepth+LEVS[esc]>A_md) A_md=r->maxdepth+LEVS[esc];
  for(int q=0;q<=MAXB;q++) A_pn[q]+=r->pornivel[q];
}
int main(int argc, char **argv){
  if(argc<10){ fprintf(stderr,"uso: busca_rb CUERPOS KG TAU TEXCL TOPL NHILOS DIRSALIDA MARGEN ORDEN [arg]\n  ORDEN: trabaja <segundos> [semilla] | estado | une <salida.bin>\n"); return 1; }
  int ns[MAXB], nb=0; char *s=argv[1]; while(*s){ ns[nb++]=strtol(s,&s,10); if(*s==',') s++; }
  KG=atoi(argv[2]); TAU=atof(argv[3]); TEXCL=atof(argv[4]); TOPL=atoi(argv[5]); int nth=atoi(argv[6]);
  snprintf(DIRSAL,sizeof DIRSAL,"%s",argv[7]); double margin=atof(argv[8]); TSEARCH=TAU+margin;
  if(getenv("RB_PHI")) PHI=atof(getenv("RB_PHI"));
  if(getenv("RB_NIVEL_MIN")) NIVEL_MIN=atoi(getenv("RB_NIVEL_MIN"));
  if(getenv("RB_SOBRA_MIN")) SOBRA_MIN=atof(getenv("RB_SOBRA_MIN"));
  if(getenv("RB_TRAZA")) TRAZA=atoi(getenv("RB_TRAZA"));
  if(getenv("RB_SUELO")) SUELO=atof(getenv("RB_SUELO"));
  if(getenv("RB_TOPE_NODOS")) TOPE_NODOS=atol(getenv("RB_TOPE_NODOS"));
  setup(nb,ns);
  NTOP= nb>=2? 5: 2; if(getenv("RB_NTOP")) NTOP=atoi(getenv("RB_NTOP"));
  if(NIVEL_MIN<1) NIVEL_MIN=1; if(NIVEL_MIN>NB) NIVEL_MIN=NB;
  for(int b=0;b<nb;b++){ DLO[PIDX[b][0]]=-TEXCL; DHI[PIDX[b][0]]=TEXCL; DLO[PIDX[b][1]]= b==0?0:-TEXCL; DHI[PIDX[b][1]]=TEXCL;
    if(PIDX[b][2]>=0){ DLO[PIDX[b][2]]=0; DHI[PIDX[b][2]]=ceil(2*M_PI/ns[b]*1024+1)/1024; } }
  for(int e=0;e<NESC;e++){ LEVS[e]=TOPL+5*e; EST[e]=calloc(1L<<LEVS[e],1); }
  T0G=ahora(); T0W=(long)time(NULL); long NJ0=1L<<LEVS[0];
  const char *orden=argv[9];
  if(!strcmp(orden,"trabaja")){
    double seg= argc>10? atof(argv[10]): 60; unsigned long semilla= argc>11? strtoul(argv[11],0,10): 1;
    if(nth<1||nth>128||!(seg>0)||!(seg<1e7)){ fprintf(stderr,"PARADA: hilos (%d) o segundos (%g) no validos. Uso: ... NHILOS(1..128) ... trabaja <segundos> [semilla]\n",nth,seg); return 1; }
    LIMITE=T0G+seg; lee_paquetes(0);
    for(long j=0;j<NJ0;j++) recorre(0,j,pendiente);
    long pend0=ncola;
    unsigned long long x=88172645463325252ULL*semilla+1;       /* barajado determinista (xorshift) */
    for(long j=ncola-1;j>0;j--){ x^=x<<13; x^=x>>7; x^=x<<17; long r=(long)(x%(unsigned long long)(j+1)); Id t=COLA[j]; COLA[j]=COLA[r]; COLA[r]=t; }
    if(getenv("RB_PRIMERO")){         /* trabajos (del primer escalón) que se atienden antes: se llevan al final de la cola */
      long lista[256], nl=0; char *q=getenv("RB_PRIMERO"); while(*q && nl<256){ lista[nl++]=strtol(q,&q,10); if(*q==',') q++; else if(*q) break; }
      long fin=ncola-1; for(long i=ncola-1;i>=0;i--){ long raiz=COLA[i].j&(NJ0-1); int esta=0; for(long u=0;u<nl;u++) if(lista[u]==raiz) esta=1;
        if(esta){ Id t=COLA[i]; COLA[i]=COLA[fin]; COLA[fin]=t; fin--; } } }
    pthread_t th[128]; pthread_attr_t at; pthread_attr_init(&at); pthread_attr_setstacksize(&at,256<<20);
    for(long i=0;i<nth;i++) pthread_create(&th[i],&at,worker,(void*)i); for(int i=0;i<nth;i++) pthread_join(th[i],0);
    printf("{\"orden\":\"trabaja\",\"pendientes_al_empezar\":%ld,\"hechos_ahora\":%ld,\"partidos_ahora\":%ld,\"pendientes_al_acabar\":%ld,\"hojas_ahora\":%ld,\"nodos_ahora\":%ld,\"segundos\":%.1f}\n",pend0,ndone,npartidos,ncola,totleaves,totnodes,ahora()-T0G);
    return 0;
  }
  for(int e=0;e<NESC;e++) REGS[e]=calloc(1L<<LEVS[e],sizeof(Reg));
  if(!strcmp(orden,"estado")){
    lee_paquetes(0); for(long j=0;j<NJ0;j++) recorre(0,j,acumula);
    printf("{\"orden\":\"estado\",\"trabajos_hechos\":%ld,\"trabajos_pendientes\":%ld,\"volumen_hecho\":%.6f,\"hojas\":%ld,\"nodos\":%ld,\"combinadas\":%ld,\"cpu_s\":%.1f,\"min_cota\":%.12f,\"trabajo_mas_largo_s\":%.1f,\"trabajo_mayor_hojas\":%ld,\"por_nivel\":[",A_hechos,A_pend,A_volh,A_L,A_N,A_C,A_seg,A_mL,A_mx,A_mxl);
    for(int q=1;q<=NB;q++) printf("%s%ld",q>1?",":"",A_pn[q]);
    printf("]}\n");
    return 0;
  }
  if(!strcmp(orden,"une")){
    for(int e=0;e<NESC;e++) BUFS[e]=calloc(1L<<LEVS[e],sizeof(uint8_t*));
    lee_paquetes(1); for(long j=0;j<NJ0;j++) recorre(0,j,acumula);
    if(A_pend){ fprintf(stderr,"PARADA: faltan %ld trabajos; no se une\n",A_pend); return 3; }
    OF=fopen(argv[10],"wb"); if(!OF){ perror("salida"); return 4; }
    const char magic[8]={'C','1','3','B','C','E','R','T'}; fwrite(magic,1,8,OF); emit(0,0); long tam=ftell(OF); fclose(OF);
    printf("{\"bodies\":\"%s\",\"KG\":%d,\"MD\":%d,\"tau\":%.17g,\"texcl\":%.17g,\"nodes\":%ld,\"leaves\":%ld,\"excluded\":%ld,\"combo_leaves\":%ld,\"tree_bytes\":%ld,\"min_search_bound\":%.12f,\"maxdepth\":%d,\"domain\":[",argv[1],KG,MD,TAU,TEXCL,2*A_L-1,A_L,A_E,A_C,tam-8,A_mL,A_md);
    for(int k=0;k<NP;k++) printf("%s[%.17g,%.17g]",k?",":"",DLO[k],DHI[k]); printf("]}\n");
    return 0;
  }
  fprintf(stderr,"orden desconocida\n"); return 1;
}

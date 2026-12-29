/* One climber, drawn from joints. Units are centimetres, feet on y=0, facing right. Everything is worked out from one number, the step phase, so it is smooth at any frame rate. */
const Climber=(()=>{const TAU=Math.PI*2,mix=(a,b,t)=>a+(b-a)*t,cl=(v,a=0,b=1)=>Math.max(a,Math.min(b,v)),sm=(a,b,v)=>{v=cl((v-a)/(b-a));return v*v*v*(v*(v*6-15)+10)};
const TH=45,SH=43,ST=.60,HALF=26;
/* foot path: planted while the body passes over it, then lifted and swung with matched speed at both ends */
function foot(p,slope,lift){p=((p%1)+1)%1;let x,y,a;if(p<ST){const u=p/ST;x=mix(HALF,-HALF,u);y=0;a=-.10*(1-sm(0,.16,u))+0;const heel=sm(.66,1,u);y+=heel*7;a+=heel*.62;x+=heel*4}
 else{const u=(p-ST)/(1-ST),v=-2*HALF*(1-ST)/ST,x0=-HALF+4,x1=HALF,u2=u*u,u3=u2*u;x=(2*u3-3*u2+1)*x0+(u3-2*u2+u)*v*.6+(-2*u3+3*u2)*x1+(u3-u2)*v*.9;y=7*(1-u)**2*(1+2*u)+lift*Math.sin(Math.PI*Math.pow(u,.82))**1.35;a=.62*(1-sm(0,.42,u))-.24*Math.sin(Math.PI*u)**2*sm(.3,.7,u)-.10*sm(.7,1,u)}
 return{x,y:y+x*slope,a:a-Math.atan(slope)}}
function ik(ax,ay,bx,by,l1,l2,s){let dx=bx-ax,dy=by-ay,d=Math.hypot(dx,dy);const m=(l1+l2)*.9985;if(d>m){dx*=m/d;dy*=m/d;d=m}const c=cl((l1*l1+d*d-l2*l2)/(2*l1*d),-1,1),t=Math.atan2(dy,dx)+s*Math.acos(c);return[ax+Math.cos(t)*l1,ay+Math.sin(t)*l1]}
 /* how far the body moves in one full cycle, so the planted foot never slides */
return{foot,ik,stride:2*HALF/ST,sm,mix,cl}})();
/* The climber as a real 3D figure, worked out afresh for every frame from one number, the step phase.
   Centimetres; x is the way ahead, y is up, z comes towards the camera. Planted feet never slide. */
const Body=(()=>{const TAU=Math.PI*2,{mix,cl,sm,foot,ik}=Climber,TH=45,SH=43;
const add=(a,b,k=1)=>[a[0]+b[0]*k,a[1]+b[1]*k,a[2]+b[2]*k],sub=(a,b)=>[a[0]-b[0],a[1]-b[1],a[2]-b[2]],dot=(a,b)=>a[0]*b[0]+a[1]*b[1]+a[2]*b[2],crs=(a,b)=>[a[1]*b[2]-a[2]*b[1],a[2]*b[0]-a[0]*b[2],a[0]*b[1]-a[1]*b[0]],nm=a=>{const l=Math.hypot(...a)||1;return[a[0]/l,a[1]/l,a[2]/l]},lp=(a,b,t)=>[mix(a[0],b[0],t),mix(a[1],b[1],t),mix(a[2],b[2],t)];
/* smooth noise that repeats nowhere near the figure */
const hs=(x,y,z)=>{const s=Math.sin(x*127.1+y*311.7+z*74.7)*43758.5453;return s-Math.floor(s)},ns=(x,y,z)=>{const X=Math.floor(x),Y=Math.floor(y),Z=Math.floor(z),f=t=>t*t*(3-2*t),u=f(x-X),v=f(y-Y),w=f(z-Z),q=k=>mix(mix(hs(X,Y,Z+k),hs(X+1,Y,Z+k),u),mix(hs(X,Y+1,Z+k),hs(X+1,Y+1,Z+k),u),v);return mix(q(0),q(1),w)};
/* a curve through knots [t, value...] */
const prof=(K,t)=>{let i=0;while(i<K.length-2&&K[i+1][0]<t)i++;const a=K[i],b=K[i+1],u=cl((t-a[0])/(b[0]-a[0])),s=u*u*(3-2*u);return a.slice(1).map((v,j)=>mix(v,b[j+1],s))};
const M={jacket:0,trouser:1,boot:2,sole:3,pack:4,strap:5,mat:6,glove:7,skin:8,scarf:9,glass:10,helmet:11,steel:12,lamp:13,bottle:14,sleeve:15};
/* parts are grids of rings; g(i) gives each ring: centre, two axes, two reaches, roundness and a bump */
const PARTS=[];let NV=0;const IDX=[];
const part=(mat,nu,nv,ring,bump)=>{const o={mat,nu,nv,ring,bump,at:NV,sg:0,cs:[],sn:[]};for(let j=0;j<=nv;j++){o.cs.push(Math.cos(j/nv*TAU));o.sn.push(Math.sin(j/nv*TAU))}const W=nv+1;for(let i=0;i<nu-1;i++)for(let j=0;j<nv;j++){const a=NV+i*W+j,b=a+1,c=a+W,d=c+1;IDX.push(a,c,b,b,c,d)}NV+=nu*W;PARTS.push(o);return o};
const pw=(v,e)=>e===1?v:Math.sign(v)*Math.abs(v)**e;
/* everything the parts need to know about this moment */
function pose(ph,slope,lift=15){const s=q=>Math.sin(TAU*(ph+q)),bob=2.1*Math.cos(2*TAU*(ph-.30)),surge=1.8*Math.sin(2*TAU*(ph-.05)),lean=.24+slope*.62+.030*Math.sin(2*TAU*(ph+.08));
 const sway=1.6*s(-.05),hip=[surge+1,TH+SH+5.6+bob,sway],up=[Math.sin(lean),Math.cos(lean),0],fw=[Math.cos(lean),-Math.sin(lean),0];
 const T=(u,v,z=0)=>{const c=u>20?(u-20)**2*.0042:0;return[hip[0]+up[0]*u+fw[0]*(v+c),hip[1]+up[1]*u+fw[1]*(v+c),hip[2]*(1-u/90)+z]};
 const twist=.10*s(.02),fL=foot(ph,slope,lift),fR=foot(ph+.5,slope,lift);
 const leg=(f,sd)=>{const h=add(hip,[sd*2.0*s(0),sd*1.0*s(.1),sd*8.6]),a=[f.x-2.5*Math.cos(f.a)+10*Math.sin(f.a),f.y+10*Math.cos(f.a)+2.5*Math.sin(f.a),sd*7.6],k2=ik(h[0],h[1],a[0],a[1],TH,SH,1),d=[a[0]-h[0],a[1]-h[1]],k=[k2[0],k2[1],mix(h[2],a[2],.5)+sd*1.4];
  return{f,h,k,a,sd,bend:cl(1-(dot(nm(sub(k,h)),nm(sub(a,k)))),0,1.4)}};
 const sh=T(46,-1),pole=(q0,sd)=>{const q=(((ph+q0)%1)+1)%1,St=.56,rng=30,b=30-rng*2*St/.6*.9;let tx,ty=0;if(q<St)tx=mix(30,b,q/St);else{const u=(q-St)/(1-St);tx=mix(b,30,sm(0,1,u));ty=13*Math.sin(Math.PI*u)**1.4}return{tip:[tx+4,ty+(tx+4)*slope,sd*25],h:[mix(sh[0]+17,tx+12,.42)+2,sh[1]-19+4*Math.sin(TAU*(q-.12))+(q>=St?3*Math.sin(Math.PI*(q-St)/(1-St)):0),sd*21]}};
 const arm=(p,sd)=>{const a=add(T(45,-1,sd*15.5),fw,sd*-15*twist),w=p.h,dv=sub(w,a),d=Math.min(56.5,Math.hypot(...dv)),e=nm(dv),L1=30,L2=27.5,x=(L1*L1+d*d-L2*L2)/(2*d),r=Math.sqrt(Math.max(0,L1*L1-x*x)),hnt=[-.55,-1,sd*.6],n=nm(add(hnt,e,-dot(hnt,e)));return{a,e:add(add(a,e,x),n,r),w,sd}};
 const nod=.05*Math.sin(2*TAU*(ph+.02)),hl=lean*.35+nod,hd=T(63,3.6),hu=[Math.sin(hl),Math.cos(hl),0],hf=[Math.cos(hl),-Math.sin(hl),0],H=(u,v,z=0)=>[hd[0]+hu[0]*u+hf[0]*v,hd[1]+hu[1]*u+hf[1]*v,hd[2]+z];
 const pl=T(0,0),lag=.018*Math.sin(2*TAU*(ph-.06)),B=(u,v,z=0)=>T(u-1.1*Math.cos(2*TAU*(ph-.40)),v+u*lag,z);
 const pN=pole(.52,1),pF=pole(.02,-1);return{ph,lean,up,fw,T,B,H,hu,hf,hl,twist,near:leg(fL,1),far:leg(fR,-1),pN,pF,aN:arm(pN,1),aF:arm(pF,-1),fL,fR}}
/* a bent limb's middle line: straight, rounded at the joint, straight */
const line=(a,k,b,r,t)=>{const l1=Math.hypot(...sub(k,a)),l2=Math.hypot(...sub(b,k)),s=t*(l1+l2);if(s<l1-r)return lp(a,k,s/l1);if(s>l1+r)return lp(k,b,(s-l1)/l2);const u=(s-l1+r)/(2*r),p=lp(a,k,(l1-r)/l1),q=lp(k,b,r/l2);return lp(lp(p,k,u),lp(k,q,u),u)};
const frame=(p0,p1,ref)=>{const t=nm(sub(p1,p0)),s=nm(add(ref,t,-dot(ref,t)));return[crs(t,s),s]};
const Z=[0,0,1],limb=(mat,nu,nv,get,K,o={})=>{const S=new Float32Array(nu*(nv+1));for(let i=0;i<nu;i++)for(let j=0;j<=nv;j++){const t=i/(nu-1),q=j/nv*TAU;S[i*(nv+1)+j]=o.fold?o.fold(t,q):0}
 const o1=part(mat,nu,nv,(i,P)=>{const L=get(P),t=i/(nu-1),e=.012,f=x=>line(L[0],L[1],L[2],o.r||8,cl(x)),c=f(t),[n,s]=frame(f(t-e),f(t+e),Z),[a,b,off]=prof(K,t);return[off?add(c,n,off):c,n,s,a,b,1]},(i,j,P)=>S[i*(nv+1)+j]+0);if(o.dyn){const Dy=new Float32Array(nu*nv);for(let i=0;i<nu;i++)for(let j=0;j<nv;j++)Dy[i*nv+j]=o.dyn(i/(nu-1),j/nv*TAU,1);o1.dy=Dy;o1.get=get}return o1};
const rid=n=>1-Math.abs(2*n-1),fl=[.3,1.7,4.1];
/* trousers: loose cloth that gathers at the knee and over the boot */
for(const[k,sd]of[['far',-1],['near',1]]){limb(M.trouser,64,30,P=>{const l=P[k];return[lp(l.h,l.k,.13),l.k,l.a,l.bend]},[[0,9.6,8.2,0],[.12,10.2,8.9,0],[.30,9.5,8.7,0],[.50,8.2,7.7,.7],[.62,8.0,7.5,-.3],[.74,8.0,7.6,-1.2],[.86,7.0,7.0,-.6],[.945,7.6,7.3,.2],[1,7.9,7.6,.8]],{r:9,
 fold:(t,q)=>{const y=t*95,k=.42+.75*Math.exp(-(((t-.50)/.13)**2))+.95*sm(.78,.96,t),c=Math.cos(q),s=Math.sin(q)*sd;return k*((rid(ns(c*1.1+3,s*1.1+sd*5,y/6.2+c*.7))-.55)*1.5+(ns(c*2.1,s*2.1+7,y/3.1)-.5)*.8)-.25},
 dyn:(t,q,b)=>{const w=Math.exp(-(((t-.50)/.075)**2)),c=Math.cos(q);return w*b*(1.3*cl(-c)*Math.sin(t*150+1)-.4)}});
 /* boots */const bt=(mat,R,e,N)=>part(mat,N,22,(i,P)=>{const f=P[k].f,ca=Math.cos(f.a),sa=Math.sin(f.a),t=i/(N-1),[x,lo,hi,w]=prof(R,t),c=(lo+hi)/2;return[[f.x+x*ca+c*sa,f.y-x*sa+c*ca,sd*7.6],[sa,ca,0],Z,(hi-lo)/2,w,e]});
 bt(M.boot,[[0,-11.6,3.5,8,.1],[.05,-11,2,11,3.0],[.2,-7,2,14.5,4.6],[.42,1,2,15,4.7],[.56,5,2,12.2,4.7],[.7,9,2,9.6,5.0],[.86,14,2,8.2,4.8],[.96,17.5,2,6.6,3.3],[1,18.4,3,4.6,.1]],.72,30);
 bt(M.sole,[[0,-12,1,2.4,.1],[.03,-11.8,0,3,3.0],[.25,-6,0,3,4.7],[.5,3,.3,3,4.5],[.75,11,0,3,5.4],[.95,17.6,.4,3,3.6],[1,18.8,1.2,2.6,.1]],.6,22);
 for(let n=0;n<8;n++){const x=[-9.5,-5,4,8.5,12.5,16.5,19,-9.5][n],z=[3,-3,4,-4,4,-3,0,-3][n];part(M.steel,3,5,(i,P)=>{const f=P[k].f,ca=Math.cos(f.a),sa=Math.sin(f.a),y=.8-i*1.5,X=x+(n===6?i*1.1:0);return[[f.x+X*ca+y*sa,f.y-X*sa+y*ca,sd*7.6+z],[ca,-sa,0],Z,1.1-i*.52,.8-i*.35,1]})}
 part(M.steel,20,8,(i,P)=>{const f=P[k].f,ca=Math.cos(f.a),sa=Math.sin(f.a),q=i/19*TAU,x=3.4+15*Math.cos(q),z=5.3*pw(Math.sin(q),.6),y=.9;const p=[f.x+x*ca+y*sa,f.y-x*sa+y*ca,sd*7.6+z];return[p,[sa,ca,0],nm([Math.cos(q)*ca,-Math.cos(q)*sa,Math.sin(q)]),.5,.6,1]});
 /* crampon strap */part(M.strap,4,22,(i,P)=>{const f=P[k].f,ca=Math.cos(f.a),sa=Math.sin(f.a),x=5+i*.9,c=6.6;return[[f.x+x*ca+c*sa,f.y-x*sa+c*ca,sd*7.6],[sa,ca,0],Z,6.3-i*.45,5.1,.72]})}
/* the hem hangs over whichever thigh is forward */
const hem=(P,u)=>{let[a,b,o]=prof(TR,u);const k=sm(8,-6,u);if(k>0){let lo=99,hi=-99;for(const l of[P.near,P.far]){const d=nm(sub(l.k,l.h)),h=l.h,c=P.T(u,0),m=add(h,d,cl(5-u,0,24)),v=dot(sub(m,c),P.fw);lo=Math.min(lo,v);hi=Math.max(hi,v)}const A=Math.max(a,(hi-lo)/2+13.6);o=mix(o,(hi+lo)/2,k);a=mix(a,A,k);b=mix(b,b+1,k)}return[a,b,o,mix(.92,.60,k)]};
/* jacket: padded, with a hem below the hips */
const quilt=(d,w)=>Math.abs(Math.sin(Math.PI*d/w))**.55;
const TR=[[-15,15.2,20.6,1.2],[-9,14.6,19.6,.8],[-1,12.9,16.8,.3],[8,11.8,15.2,.2],[22,12.6,16.6,.4],[36,12.6,18.0,.0],[44,11.0,17.6,-.8],[50,9.2,13.4,-1.2],[55,7.8,9.0,-.6],[61,7.9,8.4,.2]];
{const nu=76,nv=44;part(M.jacket,nu,nv,(i,P)=>{const u=-15+76*i/(nu-1),[a,b,o,e]=hem(P,u),c=P.T(u,o),[n,s]=frame(P.T(u-1,o),P.T(u+1,o),Z),w=P.twist*cl((u+5)/50)*1.0;return[c,add(n,s,w),add(s,n,-w),a,b,e]},(i,j)=>{const u=-15+76*i/(nu-1),q=j/nv*TAU,c=Math.cos(q),s=Math.sin(q);return(u<52?1.15*(quilt(u+1,6.6)-.62)*1.35:.5*(quilt(u,4)-.7))+(ns(c*3.1+9,s*3.1,u/2.6)-.5)*1.0*(u<52?1:.4)});
 /* hem, inside */part(M.jacket,3,nv,(i,P)=>{const u=-15+i*2.5,[a,b,o,e]=hem(P,u);return[P.T(u,o),P.fw,Z,a-.8-i*3,b-.8-i*3,e]})}
for(const[k,sd]of[['aF',-1],['aN',1]]){limb(M.sleeve,58,26,P=>{const a=P[k],d=nm(sub(a.w,a.e));return[add(a.a,nm(sub(a.a,a.e)),4),a.e,add(a.w,d,-4),cl(1-dot(nm(sub(a.e,a.a)),d),0,1.4)]},[[0,3,3,0],[.05,7.4,6.8,0],[.12,8.6,7.6,0],[.3,7.6,7.0,0],[.52,6.4,6.2,-.3],[.7,6.2,6.0,0],[.92,5.2,5.2,0],[1,4.4,4.4,0]],{r:7,fold:(t,q)=>{const y=t*60,c=Math.cos(q),s=Math.sin(q);return.95*(quilt(y+1,6.4)-.72)+(ns(c*2.4+sd*4,s*2.4,y/2.4)-.5)*.9},dyn:(t,q,b)=>Math.exp(-(((t-.53)/.08)**2))*b*(.9*cl(Math.cos(q))*Math.sin(t*120)-.3)});
 /* gloves */const g=P=>{const a=P[k],p=sd>0?P.pN:P.pF,d=nm(sub(p.tip,p.h));return[a,nm(sub(a.w,a.e)),d]};
 part(M.glove,16,18,(i,P)=>{const[a,d]=g(P),t=i/15,[r,e]=prof([[0,4.9,4.9],[.3,5.2,5.0],[.42,4.2,4.2],[.62,5.4,4.8],[.85,4.8,4.4],[1,.1,.1]],t),c=add(a.w,d,-8+t*13.5),[n,s]=frame(a.e,a.w,Z);return[c,n,s,r,e,.9]},(i,j)=>.25*Math.sin(j*2.1)*(i>9&&i<15?1:0));
 part(M.glove,8,10,(i,P)=>{const[a,d]=g(P),t=i/7,r=2.1*Math.sqrt(Math.max(0,1-(2*t-1)**4));return[add(add(a.w,d,1.5+t*2),[0,3.2+t*2.6,-sd*2.5],1),d,Z,r,r,1]});
 /* poles */const pl=(mat,n,f)=>part(mat,n,10,(i,P)=>{const p=sd>0?P.pN:P.pF,d=nm(sub(p.tip,p.h)),L=Math.hypot(...sub(p.tip,p.h)),[s,r]=f(i,L),[a,b]=frame(p.h,p.tip,Z);return[add(p.h,d,s),a,b,r,r,1]});
 pl(M.steel,4,(i,L)=>[[-4,L*.45,L*.451,L][i],[.85,.8,.62,.4][i]]);pl(M.strap,7,i=>[[-9,-8.6,-6.5,-4,5,8,8.2][i],[.1,1.9,2.1,1.5,1.6,1.5,.1][i]]);pl(M.strap,4,(i,L)=>[L-[8,7.4,6.8,6.6][i],[.4,2.4,4.2,.3][i]])}
/* rucksack */
const box=(mat,u0,u1,K,nu=26,nv=36,e=.62,bump)=>part(mat,nu,nv,(i,P)=>{const t=i/(nu-1),[bk,ft,w]=prof(K,t),u=mix(u0,u1,t);return[P.B(u,-(bk+ft)/2),P.fw,Z,(bk-ft)/2,w,e]},bump);
const crease=(k,s)=>(i,j)=>(ns(i*.42+s,Math.cos(j/36*TAU)*2.4,Math.sin(j/36*TAU)*2.4)-.5)*k;
box(M.pack,-4,55,[[0,18,16,1],[.03,25,12.4,10],[.10,30,12,13.6],[.35,34,12,15],[.7,33,12,15],[.92,30,12,14],[.99,24,12.5,10],[1,18,16,1]],34,36,.62,crease(1.7,3));
box(M.pack,50,66,[[0,28,14,10],[.08,33,10.5,14.6],[.45,33.5,10,15.2],[.8,30,11,13.4],[.97,24,14,8],[1,20,18,1]],20,36,.66,crease(1.3,8));
box(M.pack,8,34,[[0,33,30,4],[.08,38,30,9.5],[.6,39,30,10],[.94,36,30,9],[1,33,30,3]],18,36,.6,crease(1.2,5));
for(const[u,g]of[[16,.7],[39,.7]])box(M.strap,u,u+2.2,[[0,34.2+g,11.4,15.3+g],[1,34.2+g,11.4,15.3+g]],3,36,.62);
box(M.strap,49.5,51,[[0,33.4,10,15.4],[1,33.4,10,15.4]],3,36,.64);
/* sleeping mat, rolled, under the bag */
part(M.mat,20,26,(i,P)=>{const t=i/19,r=[.1,6.6,7.4][Math.min(i,2)]&&(i===0||i===19?.1:i===1||i===18?6.9:7.5);return[P.B(-9.5,-21,mix(-21,21,cl((i-1)/17))),P.fw,P.up,r,r,1]},(i,j)=>.18*Math.sin(j*1.3+i));
for(const z of[-11,11])part(M.strap,3,24,(i,P)=>[P.B(-9.5,-21,z-1.2+i*1.2),P.fw,P.up,8.1,8.1,1]);
/* bottle in the side pocket */
part(M.bottle,12,18,(i,P)=>{const[u,r]=prof([[0,2,.1],[.05,2,3.7],[.75,23,3.7],[.85,25.5,2.2],[.87,25.6,2.7],[.97,28.6,2.7],[1,28.7,.1]],i/11);return[P.B(u,-21,17.2),P.fw,Z,r,r,1]});
part(M.pack,8,20,(i,P)=>{const[u,r]=prof([[0,0,.1],[.1,0,4.2],[.9,13,4.5],[1,13,3.7]],i/7);return[P.B(u,-21,16.6),P.fw,Z,r+.6,r,.9]});
/* ice axe on the back */
part(M.steel,4,10,(i,P)=>{const u=mix(4,62,i/3);return[P.B(u,-39.5+u*.09,7),P.fw,Z,1.1,.8,1]});part(M.steel,12,8,(i,P)=>{const t=i/11;return[P.B(63-10*(t-.45)**2*2.2,-46+t*24,7),P.up,Z,1.6*(1-.75*Math.abs(2*t-1)),.55,1]});
/* shoulder straps and hip belt */
for(const sd of[-1,1]){const K=[[0,50,-11,8],[.18,54.5,-3,9],[.36,49,8.4,9.6],[.6,36,13.6,9.8],[.82,23,8,14.2],[1,16,-12,14.5]],f=(P,t)=>{const x=cl(t)*(K.length-1),i=Math.min(K.length-2,x|0),u=x-i,c=j=>{const g=k=>K[cl(k,0,K.length-1)][j],a=g(i-1),b=g(i),d=g(i+1),e=g(i+2);return b+.5*u*(d-a+u*(2*a-5*b+4*d-e+u*(3*(b-d)+e-a)))};return P.T(c(1),c(2),sd*c(3))};part(M.strap,30,12,(i,P)=>{const t=i/29,c=f(P,t),a=f(P,cl(t-.02)),b=f(P,cl(t+.02)),[n,s]=frame(a,b,Z);return[c,n,s,1.5,3.0,.8]})}
part(M.strap,5,44,(i,P)=>{const u=2+i*1.5,[a,b,o,e]=hem(P,u);return[P.T(u,o),P.fw,Z,a+1.5,b+1.4,e]});
/* head: scarf up over the nose, goggles, helmet, lamp */
part(M.skin,16,24,(i,P)=>{const t=i/15,y=-Math.cos(t*Math.PI),r=Math.sqrt(1-y*y)+.001;return[P.H(y*10.5,.6),P.hf,Z,r*9.2,r*7.4,1]});
part(M.scarf,30,30,(i,P)=>{const t=i/29,[u,o,a,b]=prof([[0,-15,-7.5,7.2,8.6],[.25,-9.4,-3.0,8.6,9.2],[.5,-5,.3,9.0,8.4],[.75,-4.4,1.3,9.9,8.4],[.92,-2.6,1.5,10.6,8.4],[1,-2.4,1.2,9.2,7.6]],t);return[P.H(u,o),P.hf,Z,a,b,1]},(i,j)=>(rid(ns(i*.34+j*.10,Math.cos(j/30*TAU)*1.7,Math.sin(j/30*TAU)*1.7))-.5)*1.5*(1-i/40));
const gog=(mat,q0,q1,y0,y1,g)=>part(mat,14,26,(i,P)=>{const t=i/13,y=mix(y0,y1,t),k=Math.sqrt(1-(y/13)**2),e=Math.sin(Math.PI*cl(t))**.35;return[P.H(y,.9),P.hf,Z,(9.9+g*e)*k,(8.0+g*e*.8)*k,1]});
gog(M.strap,0,0,-3.2,3.6,1.0);
part(M.glass,16,24,(i,P)=>{const t=i/15,y=mix(-3.6,4.1,t),e=Math.sin(Math.PI*cl(t,.02,.98))**.4;return[P.H(y,4.9),P.hf,Z,2.0+6.0*e,3+5.6*e,.8]});
part(M.helmet,26,40,(i,P)=>{const t=i/25,q=mix(-.16,1,t)*Math.PI/2,c=Math.cos(q),y=Math.sin(q),g=t<.03?-1:0;return[P.H(5.2+y*11.0,-.4+(1-y)*.4),P.hf,Z,Math.max(.05,c*12.3+g),Math.max(.05,c*10.3+g),.95]},(i,j)=>{const t=i/25,s=Math.abs(((j/40*TAU+Math.PI)%TAU)-Math.PI);return t>.28&&t<.72&&s>.5&&s<2.4&&(j%5<2)?-.55:0});
part(M.helmet,4,40,(i,P)=>[P.H(3.2+i*.7,0),P.hf,Z,12.7+[-.6,.4,.4,-.5][i],10.5+[-.6,.3,.3,-.5][i],.95]);
part(M.strap,3,40,(i,P)=>[P.H(7+i*.9,-.4),P.hf,Z,12.35-i*.1,10.35-i*.1,.95]);
part(M.strap,8,14,(i,P)=>{const t=i/7;return[P.H(8,10.8+t*4.2),P.hu,Z,[.1,2.6,2.9,2.9,2.9,2.8,2.5,.1][i],[.1,3.2,3.6,3.6,3.6,3.4,3,.1][i],.7]});
part(M.lamp,3,14,(i,P)=>[P.H(8,15.0+i*.25),P.hu,Z,[1.9,1.8,.05][i],[2.3,2.2,.05][i],.9]);
/* fixed numbers per point: material and where it is on the cloth */
const FIX=new Float32Array(NV*3);for(const p of PARTS)for(let i=0;i<p.nu;i++)for(let j=0;j<=p.nv;j++)FIX.set([p.mat,i/(p.nu-1),j/p.nv],(p.at+i*(p.nv+1)+j)*3);
const DYN=new Float32Array(NV*6);
function mesh(P){const D=DYN;for(const p of PARTS){const W=p.nv+1;if(p.bump&&!p.st){p.st=new Float32Array(p.nu*p.nv);for(let i=0;i<p.nu;i++)for(let j=0;j<p.nv;j++)p.st[i*p.nv+j]=p.bump(i,j,P)}const bd=p.dy?p.get(P)[3]:0;for(let i=0;i<p.nu;i++){const[c,n,s,a,b,e]=p.ring(i,P);for(let j=0;j<W;j++){const x=pw(p.cs[j],e),y=pw(p.sn[j],e),k=i*p.nv+j%p.nv,d=a>1?(p.st?p.st[k]:0)+(p.dy?p.dy[k]*bd:0):0,A=x*(a+d),B=y*(b+d),q=(p.at+i*W+j)*6;D[q]=c[0]+n[0]*A+s[0]*B;D[q+1]=c[1]+n[1]*A+s[1]*B;D[q+2]=c[2]+n[2]*A+s[2]*B}}
  for(let i=0;i<p.nu;i++){const i0=Math.max(0,i-1),i1=Math.min(p.nu-1,i+1);for(let j=0;j<W;j++){const j0=(j+p.nv-1)%p.nv,j1=(j+1)%p.nv,a=(p.at+i0*W+j)*6,b=(p.at+i1*W+j)*6,c=(p.at+i*W+j0)*6,d=(p.at+i*W+j1)*6,ux=D[b]-D[a],uy=D[b+1]-D[a+1],uz=D[b+2]-D[a+2],vx=D[d]-D[c],vy=D[d+1]-D[c+1],vz=D[d+2]-D[c+2];let x=uy*vz-uz*vy,y=uz*vx-ux*vz,z=ux*vy-uy*vx;const l=(p.sg||1)/(Math.hypot(x,y,z)||1),q=(p.at+i*W+j)*6;D[q+3]=x*l;D[q+4]=y*l;D[q+5]=z*l}}
  if(!p.sg){let t=0;for(let i=1;i<p.nu-1||i<2;i++){const c=p.ring(Math.min(i,p.nu-1),P)[0];for(let j=0;j<p.nv;j++){const q=(p.at+Math.min(i,p.nu-1)*W+j)*6;t+=(D[q]-c[0])*D[q+3]+(D[q+1]-c[1])*D[q+4]+(D[q+2]-c[2])*D[q+5]}}p.sg=t<0?-1:1;if(p.sg<0)for(let q=p.at*6;q<(p.at+p.nu*W)*6;q+=6){D[q+3]*=-1;D[q+4]*=-1;D[q+5]*=-1}}}return D}
return{pose,mesh,FIX,IDX,NV,M}})();
/* Lights the figure and draws it, smooth-edged, into a picture of exactly the size it is shown. */
function Walker(gl){const TAU=Math.PI*2,{sm,mix}=Climber,sh=(t,s)=>{const x=gl.createShader(t);gl.shaderSource(x,s);gl.compileShader(x);if(!gl.getShaderParameter(x,gl.COMPILE_STATUS))console.error(gl.getShaderInfoLog(x));return x},
 prog=(v,f)=>{const p=gl.createProgram();gl.attachShader(p,sh(gl.VERTEX_SHADER,v));gl.attachShader(p,sh(gl.FRAGMENT_SHADER,f));gl.linkProgram(p);const u={};for(let i=0,n=gl.getProgramParameter(p,gl.ACTIVE_UNIFORMS);i<n;i++){const a=gl.getActiveUniform(p,i);u[a.name]=gl.getUniformLocation(p,a.name)}return{p,u}};
 const H=`#version 300 es
precision highp float;precision highp int;precision highp sampler2DShadow;
`,LV=`vec3 lp(vec3 p){return vec3(dot(p-vec3(0,90,0),LX)/125.,dot(p-vec3(0,90,0),LY)/125.,-dot(p-vec3(0,90,0),LD)/160.);}`;
 const body=prog(H+`layout(location=0) in vec3 p;layout(location=1) in vec3 n;layout(location=2) in vec3 f;out vec3 P,N;out vec2 V;flat out int M;uniform float F;
void main(){P=p;N=n;V=f.yz;M=int(f.x+.5);gl_Position=vec4((p.x-p.z*.30)*F/95.,-((p.y-p.z*.05)+25.)/112.5+1.,-p.z/120.,1);}`,
H+`in vec3 P,N;in vec2 V;flat in int M;out vec4 o;uniform sampler2DShadow S;uniform vec3 LX,LY,LD,key,sky,snow,rim,RD;uniform float g,glow;
float h1(vec2 p){p=fract(p*vec2(123.34,456.21));p+=dot(p,p+45.32);return fract(p.x*p.y);}
float ns(vec2 p){vec2 i=floor(p),f=fract(p);f=f*f*(3.-2.*f);return mix(mix(h1(i),h1(i+vec2(1,0)),f.x),mix(h1(i+vec2(0,1)),h1(i+vec2(1,1)),f.x),f.y);}
`+LV+`
void main(){vec3 n=normalize(N),v=normalize(vec3(.29,.05,1.));
 vec3 b=vec3(.5);float sn=0.;float ro=.75,sheen=.25,bm=.0;vec2 q=V;
 if(M==0||M==15){b=vec3(.70,.012,.018);sheen=.45;bm=.13;q*=vec2(150.,110.);b*=.80+.36*ns(V*vec2(40.,24.));float w=M==0?abs(sin(3.1416*(V.x*76.-14.)/6.6)):abs(sin(3.1416*(V.x*60.+1.)/6.4));b*=mix(.40,1.,smoothstep(.02,.40,w));if(M==0){float z=abs(V.y-.0);z=min(z,1.-z);b*=mix(.25,1.,smoothstep(.002,.007,z));}}
 else if(M==1){b=vec3(.014,.022,.060);sheen=.30;b*=.7+.6*ns(V*vec2(26.,14.));bm=.14;q*=vec2(220.,120.);}
 else if(M==2){b=vec3(.030,.034,.045);ro=.42;bm=.10;q*=vec2(70.,60.);if(V.x>.30&&V.x<.36)b=vec3(.7,.02,.03);}
 else if(M==3){b=vec3(.012);}
 else if(M==4){b=vec3(.006,.070,.56);sheen=.35;b*=.75+.5*ns(V*vec2(14.,18.));bm=.14;q*=vec2(130.,150.);}
 else if(M==5){b=vec3(.014,.017,.028);bm=.2;q*=vec2(90.,120.);}
 else if(M==6){b=vec3(.02,.36,.40);bm=.08;q*=vec2(80.,60.);}
 else if(M==7){b=vec3(.022,.024,.032);bm=.16;q*=vec2(40.,50.);ro=.5;}
 else if(M==8){b=vec3(.45,.24,.16);}
 else if(M==9){b=vec3(.020,.055,.17);sheen=.6;bm=.3;q*=vec2(70.,160.);}
 else if(M==11){b=vec3(.82,.85,.90);ro=.22;}
 else if(M==12){b=vec3(.50,.54,.60);ro=.25;}
 else if(M==14){b=vec3(.02,.34,.75);ro=.2;}
 if(bm>0.){float w=clamp(1.4-fwidth(q.x)*1.2-fwidth(q.y)*1.2,0.,1.);float a=ns(q),c=ns(q+vec2(.6,0.)),d=ns(q+vec2(0.,.6));vec3 t=normalize(cross(n,vec3(.3,1.,.1))),s=cross(n,t);n=normalize(n+bm*w*2.*((c-a)*t+(d-a)*s));}
 if(M==1||M==2||M==4||M==6||M==11){float k=M==1||M==2?smoothstep(26.,0.,P.y)*.75:smoothstep(.55,.95,n.y)*.55;vec2 e=V*(M==1?vec2(60.,16.):M==2?vec2(26.,14.):vec2(22.,20.));sn=smoothstep(.60,.86,ns(e)*.45+ns(e*2.6)*.35+ns(e*6.)*.2+k*.40-.10)*smoothstep(.0,.2,k)*.85;b=mix(b,vec3(.80,.85,.92),sn);}
 vec3 L=lp(P+normalize(N)*1.1);L=L*.5+.5;float s=0.,oc=0.;float r=h1(gl_FragCoord.xy)*6.283;
 for(int i=0;i<8;i++){float a=float(i)*2.4+r,k=sqrt((float(i)+.5)/8.);vec2 e=vec2(cos(a),sin(a))*k;s+=texture(S,vec3(L.xy+e*.0045,L.z-.0035));oc+=texture(S,vec3(L.xy+e*.045,L.z-.012));}s/=8.;oc=oc/8.;
 float nl=dot(n,LD),d=max(nl*.88+.12,0.)*s,up=n.y*.5+.5,ao=mix(.42,1.,oc)*mix(.55,1.,smoothstep(0.,60.,P.y+20.*up));float fr=pow(1.-max(dot(n,v),0.),3.);
 vec3 h=normalize(LD+v);float sp=pow(max(dot(n,h),0.),mix(110.,7.,ro))*mix(1.1,.05,smoothstep(.2,.6,ro))*s;
 vec3 amb=mix(snow,sky,up)*ao;
 vec3 c=b*(amb+key*d)+key*sp+(amb*.55+key*.10*s)*fr*sheen*(b*.7+.12);
 float rr=pow(1.-max(dot(n,v),0.),2.2)*max(dot(n,RD)+.15,0.);c+=rim*rr*(b*.75+.10)*(.55+.45*ao);
 if(M==10){vec3 f=reflect(-v,n);float y=f.y*.5+.5;c=mix(vec3(.10,.01,.16),mix(vec3(.75,.06,.40),vec3(.10,.42,1.),smoothstep(.42,.78,y)),smoothstep(.18,.5,y))*(.18+dot(key+sky,vec3(.30)))+key*pow(max(dot(n,h),0.),160.)*2.5+rim*rr*.6;}
 if(M==11){vec3 f=reflect(-v,n);c+=sky*smoothstep(.2,.9,f.y)*.22;}
 if(M==13)c=mix(vec3(.5,.55,.6)*(sky+key*.5),vec3(3.,3.4,4.),glow);
 c=c*(1.+c*.12)/(1.+c*.62);o=vec4(pow(clamp(c,0.,1.),vec3(1./2.2)),1.);}`),
 dep=prog(H+`layout(location=0) in vec3 p;uniform vec3 LX,LY,LD;`+LV+`void main(){gl_Position=vec4(lp(p),1);}`,H+`void main(){}`),
 puff=prog(H+`layout(location=0) in vec3 p;uniform vec4 B;uniform float F;out vec2 s;void main(){vec2 q=vec2(gl_VertexID&1,gl_VertexID>>1)*2.-1.;s=q;vec2 c=B.xy+q*B.zw;gl_Position=vec4(c.x*F/95.,-(c.y+25.)/112.5+1.,-.9,1);}`,H+`in vec2 s;out vec4 o;uniform float al;uniform vec3 tint;void main(){float a=max(0.,1.-dot(s,s));a*=a*al;o=vec4(tint*a,a);}`);
 const vao=gl.createVertexArray(),dyn=gl.createBuffer(),fix=gl.createBuffer(),ib=gl.createBuffer();gl.bindVertexArray(vao);gl.bindBuffer(gl.ARRAY_BUFFER,dyn);gl.bufferData(gl.ARRAY_BUFFER,Body.NV*24,gl.DYNAMIC_DRAW);gl.enableVertexAttribArray(0);gl.vertexAttribPointer(0,3,gl.FLOAT,false,24,0);gl.enableVertexAttribArray(1);gl.vertexAttribPointer(1,3,gl.FLOAT,false,24,12);gl.bindBuffer(gl.ARRAY_BUFFER,fix);gl.bufferData(gl.ARRAY_BUFFER,Body.FIX,gl.STATIC_DRAW);gl.enableVertexAttribArray(2);gl.vertexAttribPointer(2,3,gl.FLOAT,false,0,0);gl.bindBuffer(gl.ELEMENT_ARRAY_BUFFER,ib);gl.bufferData(gl.ELEMENT_ARRAY_BUFFER,new Uint16Array(Body.IDX),gl.STATIC_DRAW);gl.bindVertexArray(null);
 const SZ=1024,st=gl.createTexture(),sf=gl.createFramebuffer();gl.bindTexture(gl.TEXTURE_2D,st);gl.texStorage2D(gl.TEXTURE_2D,1,gl.DEPTH_COMPONENT24,SZ,SZ);for(const[k,v]of[[gl.TEXTURE_MIN_FILTER,gl.LINEAR],[gl.TEXTURE_MAG_FILTER,gl.LINEAR],[gl.TEXTURE_WRAP_S,gl.CLAMP_TO_EDGE],[gl.TEXTURE_WRAP_T,gl.CLAMP_TO_EDGE],[gl.TEXTURE_COMPARE_MODE,gl.COMPARE_REF_TO_TEXTURE],[gl.TEXTURE_COMPARE_FUNC,gl.LEQUAL]])gl.texParameteri(gl.TEXTURE_2D,k,v);gl.bindFramebuffer(gl.FRAMEBUFFER,sf);gl.framebufferTexture2D(gl.FRAMEBUFFER,gl.DEPTH_ATTACHMENT,gl.TEXTURE_2D,st,0);
 const T=gl.createTexture(),tf=gl.createFramebuffer(),mf=gl.createFramebuffer(),rc=gl.createRenderbuffer(),rd=gl.createRenderbuffer(),MS=Math.min(4,gl.getParameter(gl.MAX_SAMPLES));let w=0,h=0;
 const size=(a,b)=>{if(a===w&&b===h)return;w=a;h=b;gl.bindTexture(gl.TEXTURE_2D,T);gl.texImage2D(gl.TEXTURE_2D,0,gl.RGBA8,w,h,0,gl.RGBA,gl.UNSIGNED_BYTE,null);gl.texParameteri(gl.TEXTURE_2D,gl.TEXTURE_MIN_FILTER,gl.LINEAR_MIPMAP_LINEAR);gl.texParameteri(gl.TEXTURE_2D,gl.TEXTURE_WRAP_S,gl.CLAMP_TO_EDGE);gl.texParameteri(gl.TEXTURE_2D,gl.TEXTURE_WRAP_T,gl.CLAMP_TO_EDGE);gl.bindFramebuffer(gl.FRAMEBUFFER,tf);gl.framebufferTexture2D(gl.FRAMEBUFFER,gl.COLOR_ATTACHMENT0,gl.TEXTURE_2D,T,0);gl.bindRenderbuffer(gl.RENDERBUFFER,rc);gl.renderbufferStorageMultisample(gl.RENDERBUFFER,MS,gl.RGBA8,w,h);gl.bindRenderbuffer(gl.RENDERBUFFER,rd);gl.renderbufferStorageMultisample(gl.RENDERBUFFER,MS,gl.DEPTH_COMPONENT24,w,h);gl.bindFramebuffer(gl.FRAMEBUFFER,mf);gl.framebufferRenderbuffer(gl.FRAMEBUFFER,gl.COLOR_ATTACHMENT0,gl.RENDERBUFFER,rc);gl.framebufferRenderbuffer(gl.FRAMEBUFFER,gl.DEPTH_ATTACHMENT,gl.RENDERBUFFER,rd)};
 const nm=a=>{const l=Math.hypot(...a);return a.map(x=>x/l)},cr=(a,b)=>[a[1]*b[2]-a[2]*b[1],a[2]*b[0]-a[0]*b[2],a[0]*b[1]-a[1]*b[0]];
 /* light by the hour: dusk, dawn, day; then the pink peak and the high bright shots */
 const LT={dusk:{key:[.62,.72,1.75],sky:[.13,.18,.52],snow:[.08,.12,.36],rim:[1.6,1.5,3.6],L:[-.60,.60,.36],R:[-.72,.55,-.42]},dawn:{key:[3.3,1.65,1.45],sky:[.32,.32,.72],snow:[.40,.28,.46],rim:[4.2,1.9,2.0],L:[-.66,.50,.38],R:[-.8,.5,-.3]},day:{key:[4.0,3.75,3.3],sky:[.36,.54,.92],snow:[.46,.54,.70],rim:[2.6,2.7,3.0],L:[-.55,.74,.40],R:[-.8,.5,-.3]}};LT.pink={...LT.dawn};
 const at=g=>{const[a,b,k]=g<1?[LT.dusk,LT.dawn,g]:[LT.dawn,LT.day,g-1],o={};for(const n in a)o[n]=a[n].map((v,i)=>mix(v,b[n][i],k));return o};
 let last='';return{t:T,draw(ph,W,Hh,o){const P=Body.pose(ph,o.slope),D=Body.mesh(P),l=o.light?LT[o.light]:at(o.g),F=o.flip?-1:1;size(W,Hh);
  gl.bindVertexArray(vao);gl.bindBuffer(gl.ARRAY_BUFFER,dyn);gl.bufferSubData(gl.ARRAY_BUFFER,0,D);const LD=nm(l.L),LX=nm(cr([0,1,0],LD)),LY=cr(LD,LX),V3=(p,q)=>{gl.uniform3fv(p.u.LX,q[0]);gl.uniform3fv(p.u.LY,q[1]);gl.uniform3fv(p.u.LD,q[2])};
  gl.enable(gl.DEPTH_TEST);gl.depthMask(true);gl.disable(gl.BLEND);gl.activeTexture(gl.TEXTURE0);gl.bindTexture(gl.TEXTURE_2D,null);gl.bindFramebuffer(gl.FRAMEBUFFER,sf);gl.viewport(0,0,SZ,SZ);gl.clear(gl.DEPTH_BUFFER_BIT);gl.useProgram(dep.p);V3(dep,[LX,LY,LD]);gl.drawElements(gl.TRIANGLES,Body.IDX.length,gl.UNSIGNED_SHORT,0);
  gl.bindFramebuffer(gl.FRAMEBUFFER,mf);gl.viewport(0,0,W,Hh);gl.clearColor(0,0,0,0);gl.clear(gl.COLOR_BUFFER_BIT|gl.DEPTH_BUFFER_BIT);gl.useProgram(body.p);gl.bindTexture(gl.TEXTURE_2D,st);gl.uniform1i(body.u.S,0);V3(body,[LX,LY,LD]);gl.uniform1f(body.u.F,F);for(const k of['key','sky','snow','rim'])gl.uniform3fv(body.u[k],l[k]);gl.uniform3fv(body.u.RD,nm(l.R));gl.uniform1f(body.u.glow,o.light?0:1-sm(.5,1.2,o.g));gl.drawElements(gl.TRIANGLES,Body.IDX.length,gl.UNSIGNED_SHORT,0);
  const pt=(u,v)=>{const p=P.H(u,v);return[F*(p[0]),p[1]]},mo=P.H(-4,11);
  if(o.breath!==undefined){gl.enable(gl.BLEND);gl.blendFunc(gl.ONE,gl.ONE_MINUS_SRC_ALPHA);gl.depthMask(false);gl.useProgram(puff.p);gl.uniform1f(puff.u.F,F);gl.uniform3fv(puff.u.tint,[.88,.92,1]);for(let i=0;i<6;i++){const a=((o.breath-i*.045)%1+1)%1;if(a<.55){const u=a/.55;gl.uniform1f(puff.u.al,.20*(1-u)*Math.min(1,u*6));gl.uniform4f(puff.u.B,mo[0]+5+u*10-u*u*26+i*2,mo[1]+u*13+Math.sin(i*2.1)*3,7+u*20,6+u*15);gl.drawArrays(gl.TRIANGLE_STRIP,0,4)}}gl.depthMask(true)}
  gl.bindFramebuffer(gl.READ_FRAMEBUFFER,mf);gl.bindFramebuffer(gl.DRAW_FRAMEBUFFER,tf);gl.blitFramebuffer(0,0,W,Hh,0,0,W,Hh,gl.COLOR_BUFFER_BIT,gl.NEAREST);gl.disable(gl.DEPTH_TEST);gl.bindVertexArray(null);gl.bindTexture(gl.TEXTURE_2D,T);gl.generateMipmap(gl.TEXTURE_2D);const lm=pt(8,15);return{lamp:[lm[0],-lm[1]],dir:P.hl}}}}

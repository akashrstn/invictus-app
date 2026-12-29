/* One climber, drawn from joints. Units are centimetres, feet on y=0, facing right. Everything is worked out from one number, the step phase, so it is smooth at any frame rate. */
const Climber=(()=>{const TAU=Math.PI*2,mix=(a,b,t)=>a+(b-a)*t,cl=(v,a=0,b=1)=>Math.max(a,Math.min(b,v)),sm=(a,b,v)=>{v=cl((v-a)/(b-a));return v*v*v*(v*(v*6-15)+10)};
const TH=45,SH=43,ST=.60,HALF=26;
/* foot path: planted while the body passes over it, then lifted and swung with matched speed at both ends */
function foot(p,slope,lift){p=((p%1)+1)%1;let x,y,a;if(p<ST){const u=p/ST;x=mix(HALF,-HALF,u);y=0;a=-.10*(1-sm(0,.16,u))+0;const heel=sm(.66,1,u);y+=heel*7;a+=heel*.62;x+=heel*4}
 else{const u=(p-ST)/(1-ST),v=-2*HALF*(1-ST)/ST,x0=-HALF+4,x1=HALF,u2=u*u,u3=u2*u;x=(2*u3-3*u2+1)*x0+(u3-2*u2+u)*v*.6+(-2*u3+3*u2)*x1+(u3-u2)*v*.9;y=7*(1-u)**2*(1+2*u)+lift*Math.sin(Math.PI*Math.pow(u,.82))**1.35;a=.62*(1-sm(0,.42,u))-.24*Math.sin(Math.PI*u)**2*sm(.3,.7,u)-.10*sm(.7,1,u)}
 return{x,y:y+x*slope,a:a-Math.atan(slope)}}
function ik(ax,ay,bx,by,l1,l2,s){let dx=bx-ax,dy=by-ay,d=Math.hypot(dx,dy);const m=(l1+l2)*.9985;if(d>m){dx*=m/d;dy*=m/d;d=m}const c=cl((l1*l1+d*d-l2*l2)/(2*l1*d),-1,1),t=Math.atan2(dy,dx)+s*Math.acos(c);return[ax+Math.cos(t)*l1,ay+Math.sin(t)*l1]}
/* soft limb: a tapered shape through three joints */
function limb(c,a,k,b,w0,w1,w2,w3=w1){const N=(p,q)=>{const d=Math.hypot(q[0]-p[0],q[1]-p[1])||1;return[(q[1]-p[1])/d,-(q[0]-p[0])/d]},n1=N(a,k),n2=N(k,b),nm=[n1[0]+n2[0],n1[1]+n2[1]],l=Math.hypot(...nm)||1;nm[0]/=l;nm[1]/=l;const P=(p,n,w)=>[p[0]+n[0]*w,p[1]+n[1]*w];
 const A1=P(a,n1,w0),A2=P(a,n1,-w0),bend=Math.min(1,Math.abs(n1[0]*n2[1]-n1[1]*n2[0])),K1=P(k,nm,w1*(1-.16*bend)),K2=P(k,nm,-w3*(1-.10*bend)),B1=P(b,n2,w2),B2=P(b,n2,-w2),m=(p,q,t=.5)=>[mix(p[0],q[0],t),mix(p[1],q[1],t)];
 c.beginPath();c.moveTo(...A1);const t1=P(m(a,k,.55),n1,mix(w0,w1,.45)*1.03),t2=P(m(k,b,.42),n2,mix(w1,w2,.35)*1.05),t3=P(m(k,b,.42),n2,-mix(w3,w2,.35)*1.04),t4=P(m(a,k,.55),n1,-mix(w0,w3,.45)*1.03);
 c.quadraticCurveTo(...t1,...K1);c.quadraticCurveTo(...t2,...B1);c.lineTo(...B2);c.quadraticCurveTo(...t3,...K2);c.quadraticCurveTo(...t4,...A2);c.closePath()}
const PAL={day:{jk:['#F04A5A','#B3122F','#6E0A22'],tr:['#3A4663','#1D2540','#0E1326'],bt:['#2B2F3C','#12141C','#08090D'],pk:['#3C7DFF','#1A47C9','#0B2272'],sk:'#D9A184',hm:['#FFFFFF','#CFD9E8','#8593AD'],gl:['#2C3142','#12151F','#090B11'],mt:'#C9D3E2',ln:'#06080F'}};
/* s: phase, slope (rise over run), sil: 0 full colour .. 1 dark shape, light: from which side */
function draw(c,ph,o={}){const slope=o.slope??.2,lift=o.lift??15,go=o.go??1,sil=o.sil??0,P=PAL.day,dk=o.dark||'#05070F',th=Math.atan(slope);
 const col=(q,f=1)=>{const g=c.createLinearGradient(-26,-150,34,-40);const L=o.left===false?[q[2],q[1],q[0]]:q;g.addColorStop(0,tint(L[0],sil,dk));g.addColorStop(.42,tint(L[1],sil,dk));g.addColorStop(1,tint(L[2],sil,dk));return g};
 c.save();c.scale(1,1);const Y=y=>-y;/* y up inside, flipped here */
 const bob=2.1*Math.cos(2*TAU*(ph-.30)),surge=1.8*Math.sin(2*TAU*(ph-.05)),lean=.27+slope*.62+.030*Math.sin(2*TAU*(ph+.08)),hip=[surge+1,TH+SH+9-3.4+bob*go];
 const fL=foot(ph,slope,lift),fR=foot(ph+.5,slope,lift);
 const ank=f=>[f.x-3*Math.cos(f.a)-9*Math.sin(f.a)*-1*0-2,f.y+10.5];
 const up=[Math.sin(lean),Math.cos(lean)],fw=[Math.cos(lean),-Math.sin(lean)],T=(u,v)=>[hip[0]+up[0]*u+fw[0]*v,hip[1]+up[1]*u+fw[1]*v],V=p=>[p[0],-p[1]];
 const sh=T(47,1),swing=k=>Math.sin(TAU*(ph+k));
 /* poles: each tip stays where it was planted while the body moves past, then swings to the next hold */
 const pole=k=>{const q=(((ph+k)%1)+1)%1,St=.56,rng=30;let tx,ty=0;if(q<St)tx=mix(30,30-rng*2*St/.6*.9,q/St);else{const u=(q-St)/(1-St),e=sm(0,1,u);tx=mix(30-rng*2*St/.6*.9,30,e);ty=13*Math.sin(Math.PI*u)**1.4}const tip=[hip[0]*0+tx,ty+tx*slope],h=[mix(sh[0]+17,tx+12,.42),sh[1]-15+4*Math.sin(TAU*(q-.12))+(q>=St?3*Math.sin(Math.PI*(q-St)/(1-St)):0)];return{tip,h}};
 const fl=(q)=>{c.fillStyle=col(q);c.fill()},ln=(w,s)=>{c.lineWidth=w;c.strokeStyle=s;c.lineCap=c.lineJoin='round';c.stroke()},poly=(...p)=>{c.beginPath();p.forEach((q,i)=>i?c.lineTo(...V(q)):c.moveTo(...V(q)))};
 const drawPole=p=>{const d=[p.tip[0]-p.h[0],p.tip[1]-p.h[1]],l=Math.hypot(...d),e=[d[0]/l,d[1]/l],at=t=>[p.h[0]+e[0]*t,p.h[1]+e[1]*t];poly(at(-9),at(l));ln(1.5,tint(P.mt,mix(sil,.35,.3*(1-sil)),dk));poly(at(-9),at(5));ln(3.4,tint('#14161d',sil,dk));poly(at(l-7));c.beginPath();const b=V(at(l-6));c.ellipse(b[0],b[1],3.6,1.2,Math.atan2(-e[1],e[0])+Math.PI/2,0,TAU);c.fillStyle=tint('#14161d',sil,dk);c.fill()};
 const boot=(f,a)=>{c.save();c.translate(...V([f.x,f.y]));c.rotate(f.a);c.beginPath();c.moveTo(-10,-14);c.lineTo(3,-14.5);c.quadraticCurveTo(5,-9.5,10,-8.2);c.quadraticCurveTo(17.500,-7.200,18,-3);c.lineTo(17.600,-1.500);c.lineTo(-10.500,-1.500);c.quadraticCurveTo(-12.500,-7,-10,-14);c.closePath();fl(P.bt);c.beginPath();c.moveTo(-11,-2.6);c.lineTo(18,-2.6);c.lineTo(18,-1);for(let i=0;i<7;i++){const x=17-i*4.4;c.lineTo(x,1.6);c.lineTo(x-1.6,-1)}c.lineTo(-11.500,-1);c.closePath();c.fillStyle=tint('#8a94a6',mix(sil,1,.4),dk);c.fill();c.restore()};
 const leg=(f,far)=>{const a=[f.x-2.5*Math.cos(f.a)+11*Math.sin(f.a),f.y+11*Math.cos(f.a)+2.5*Math.sin(f.a)],h=[hip[0]+(far?1:-1),hip[1]],k=ik(h[0],h[1],a[0],a[1],TH,SH,1);boot(f);limb(c,V(h),V(k),V(a),12.6,9.4,8.6,8.8);fl(P.tr);{const K=V([mix(k[0],(h[0]+a[0])/2,.10),mix(k[1],(h[1]+a[1])/2,.10)]);c.beginPath();c.arc(K[0],K[1],9.0,0,TAU);fl(P.tr)}
  /* gaiter and creases */const g=(t,w)=>{const p=[mix(k[0],a[0],t),mix(k[1],a[1],t)],n=[(a[1]-k[1])/SH,-(a[0]-k[0])/SH];return[[p[0]+n[0]*w,p[1]+n[1]*w],[p[0]-n[0]*w,p[1]-n[1]*w]]};const g1=g(.50,8.6),g2=g(1.05,8.6);poly(g1[0],g1[1],g2[1],g2[0]);c.closePath();fl(P.bt);
  if(sil<.9){c.globalAlpha=.35*(1-sil);for(const[t,w]of[[.12,6],[.24,5]]){const q=g(t,w);poly(q[0],[mix(q[0][0],q[1][0],.6),mix(q[0][1],q[1][1],.6)-1.5]);ln(.8,P.ln)}c.globalAlpha=1}};
 const arm=(p,far)=>{const s=[sh[0]+(far?2:-1),sh[1]-3],e=ik(s[0],s[1],p.h[0],p.h[1],29,28,-1);limb(c,V(s),V(e),V(p.h),8.2,6.6,4.8);fl(P.jk);if(sil<.9){const m=[mix(s[0],e[0],.75),mix(s[1],e[1],.75)];poly([m[0]-4,m[1]+3],[m[0]+3,m[1]]);c.globalAlpha=.3*(1-sil);ln(.9,P.ln);c.globalAlpha=1}c.save();c.translate(...V(p.h));c.beginPath();c.ellipse(1,0,5,5.8,-.5,0,TAU);fl(P.gl);c.beginPath();c.ellipse(4.200,-2.400,2,3.800,-1,0,TAU);fl(P.gl);c.restore()};
 const pR=pole(.02),pL=pole(.52);
 c.save();if(sil<1){c.filter='brightness(.72)'}drawPole(pL);arm(pL,1);leg(fR,1);c.restore();
 /* rucksack, carried with a slight lag */
 const lag=.018*Math.sin(2*TAU*(ph-.06)),B=(u,v)=>T(u-1.2*Math.cos(2*TAU*(ph-.40)),v+u*lag),bz=(...a)=>c.bezierCurveTo(...a.flatMap(V));
 leg(fL,0);
 c.beginPath();c.moveTo(...V(B(3,-9)));bz(B(1,-16),B(4,-30),B(10,-32));bz(B(24,-37),B(44,-36),B(52,-30));bz(B(58,-25),B(58,-13),B(53,-8));c.lineTo(...V(B(20,-6)));c.closePath();fl(P.pk);
 c.beginPath();c.moveTo(...V(B(50,-6)));bz(B(53,-14),B(53,-26),B(51,-32));bz(B(57,-36),B(65,-31),B(66,-22));bz(B(67,-12),B(62,-6),B(55,-5));c.closePath();fl(P.pk);
 {const m=V(B(4,-25));c.save();c.translate(...m);c.rotate(lean*.8);c.beginPath();c.ellipse(0,0,8.2,8.2,0,0,TAU);fl(P.gl);c.restore()}
 poly(B(50,-31),B(34,-37),B(12,-34));ln(1.3,tint('#0a1022',sil,dk));poly(B(48,-16),B(8,-20));ln(1.1,tint('#0a1022',mix(sil,.4,.4),dk));
 /* ice axe on the pack */poly(B(58,-34.5),B(-6,-30.5));ln(1.7,tint('#AEB9CB',sil,dk));poly(B(59,-42),B(61,-35),B(58.500,-29));ln(2.1,tint('#AEB9CB',sil,dk));
 /* loose strap */{const w=Math.sin(ph*TAU*2+1)*2.5;c.beginPath();c.moveTo(...V(B(14,-34)));bz(B(6,-38+w),B(2,-35+w),B(-6,-39+w*1.6));ln(1.1,tint('#0a1022',sil,dk))}
 /* jacket */c.beginPath();c.moveTo(...V(T(-9,-11)));bz(T(4,-13),T(26,-12.5),T(48,-8.5));bz(T(55,-6),T(56,4),T(51,9.5));bz(T(40,14),T(22,13.5),T(8,12.2));bz(T(0,12),T(-6,12),T(-9.5,11.2));bz(T(-11.5,4),T(-11,-4),T(-9,-11));c.closePath();fl(P.jk);
 poly(T(5,-11.5),T(4,12));ln(3.2,tint('#10131d',sil,dk));poly(T(46,-7),T(34,6),T(16,-8));ln(3.6,tint('#0c1a45',sil,dk));
 /* neck, head, helmet, lamp */const nod=.05*Math.sin(2*TAU*(ph+.02)),hl=lean*.42+nod,hd=T(62.5,5.8),hu=[Math.sin(hl),Math.cos(hl)],hf=[Math.cos(hl),-Math.sin(hl)],H=(u,v)=>[hd[0]+hu[0]*u+hf[0]*v,hd[1]+hu[1]*u+hf[1]*v];
 c.beginPath();c.moveTo(...V(T(46,-8)));bz(T(55,-9),T(58,-5),H(-3,-8));c.lineTo(...V(H(-7,6)));bz(T(56,9.5),T(52,11),T(47,10));c.closePath();fl(P.jk);
 c.beginPath();c.moveTo(...V(H(4,-8)));c.lineTo(...V(H(4,8.6)));bz(H(2.4,8.8),H(1.2,9),H(.3,10.6));bz(H(-.6,11),H(-1.4,10.4),H(-1.6,9.2));bz(H(-3,9.4),H(-4,9.4),H(-5,8.8));bz(H(-8,8),H(-9,5),H(-9,1));c.lineTo(...V(H(-7,-7)));c.closePath();c.fillStyle=tint(P.sk,sil,dk);c.fill();
 c.beginPath();c.moveTo(...V(H(-2,-8.8)));bz(H(-6,-9),H(-10,-6),H(-10.5,2));bz(H(-9,7),H(-5.5,8.6),H(-3.6,8.6));bz(H(-3,3),H(-1,-3),H(-2,-8.8));c.closePath();fl(P.gl);
 c.beginPath();c.moveTo(...V(H(2.4,10.6)));bz(H(9,11.4),H(14.8,6),H(14.6,-1));bz(H(14.4,-8),H(9,-12),H(1.5,-11));bz(H(1,-6),H(2.4,2),H(2.4,10.6));c.closePath();fl(P.hm);
 poly(H(3.400,10.600),H(7,-11));ln(1.5,tint('#10131d',sil,dk));{const l=H(6.5,11.2);c.save();c.translate(...V(l));c.rotate(hl);c.beginPath();c.roundRect(-2,-2.4,4.6,4.800,1.300);c.fillStyle=tint('#10131d',sil,dk);c.fill();c.beginPath();c.arc(2.800,0,1.700,0,TAU);c.fillStyle=o.lamp?'#F2FBFF':tint('#c8d2e0',sil,dk);c.fill();c.restore()}
 drawPole(pR);arm(pR,0);c.restore();
 return{lamp:V(H(6.5,14)),dir:hl,feet:[[fL.x,-fL.y],[fR.x,-fR.y]],mouth:V(H(-1.5,12))}}
const tint=(a,t,b)=>{if(t<=0)return a;const f=h=>[1,3,5].map(i=>parseInt(h.slice(i,i+2),16)),x=f(a),y=f(b);return`rgb(${x.map((v,i)=>Math.round(mix(v,y[i],t))).join()})`};
/* how far the body moves in one full cycle, so the planted foot never slides */
return{draw,stride:2*HALF/ST,sm,mix,cl}})();
;

/* One engine for the page, the phone and the laptop. draw() paints one moment of one timer.
   p: how much of the time has gone, 0 to 1. mins: the whole length. t: seconds since it opened. film: the short preview. */
const ENGINE=(()=>{const clamp=(v,a=0,b=1)=>Math.max(a,Math.min(b,v)),DUR={trail:TRAIL.LENGTH+3,tide:18,drops:24,wind:16,bloom:13},SEQ={bloom:['FL',84,'#00030f']},CALMSHOT=48;
/* Trail in real time: a new shot every 24 seconds, and an attack for each thing that happens.
   The start: Inner Shadow. A step done: One Focus. Half the time: Ten Thousand Shadows. More time taken on: Sword Rain.
   The last quarter: Spirit of the Fallen Star. The end: the summit. The page passes in steps, extra time and Done as `hit`. */
const SHOT=24,MARKS=[[0,'sense'],[.5,'shadows'],[.75,'star']];
function make(cv,kind,base='',keep=false){let gfx=null,two=null,seq=null,ok=0;
 if(!SEQ[kind]){gfx=SAGA.make(cv,base,{keep});for(const n in TRAIL.A)if(kind==='trail'||n==='focus'||n==='rain')gfx?.letter(n)}else{two=cv.getContext('2d',{alpha:false});const[d,n,bg]=SEQ[kind],im=[],g=i=>im[i]??=Object.assign(new Image(),{src:`${base}${d}/${String(i).padStart(3,'0')}.webp`});seq={n,bg,at:i=>{i=clamp(i,0,n-1);const a=g(i);for(let j=1;j<4;j++)if(i+j<n)g(i+j).decode?.().catch(()=>{});for(const j in im)if(Math.abs(j-i)>12&&j%8)delete im[j];if(a.complete&&a.naturalWidth)return a;for(let j=1;j<n;j++)for(const q of[im[i-j],im[i+j]])if(q?.complete&&q.naturalWidth)return q},all(){for(let i=0;i<n;i+=8)g(i)}}}
 if(!gfx&&!two)return null;
 let top=null,was=null,ev=null;
 /* the apps say when it ends, how many steps are ticked and that he is finishing; what changed becomes an attack */
 const event=(t,o)=>{if(o.end==null)return null;const h=was&&(o.finish&&!was.finish?'summit':o.end>was.end+3e4?'rain':(o.steps||0)>(was.steps||0)?'focus':'');if(h)ev={kind:h,t:h==='summit'?t-3.4:t};else if(was?.finish&&!o.finish)ev=null;was={end:o.end,steps:o.steps,finish:o.finish};return ev&&{kind:ev.kind,u:t-ev.t}};
 const live=h=>h&&h.u>=0&&(h.kind==='summit'||h.u<TRAIL.A[h.kind].d)?h:null;
 function trail(asp,t,p,mins,film,hold,hit){if(film)return TRAIL.film(p*DUR.trail,asp,hold);const full=mins*60,s=p*full,on=MARKS.map(([m,k])=>({kind:k,u:s-m*full,from:m*full})),mark=on.find(x=>full>90&&live(x)),a=live(hit)||(p>=1?{kind:'summit',u:t-(top??=t)}:mark);if(p<1)top=null;
  if(a){const f=TRAIL.attack(a.kind,a.u,t,p,asp);TRAIL.wipes(f,a.u,a.kind==='summit'?9:TRAIL.A[a.kind].d-a.u);return f}
  const n=Math.floor(s/SHOT),L=TRAIL.LIST(p),v=s-n*SHOT,f=TRAIL.shot(L[n%L.length],s,v,p,asp);f.key+=n;const since=on.map(x=>x.u-TRAIL.A[x.kind].d).filter(x=>x>=0),until=on.map(x=>-x.u).filter(x=>x>0);if(hit&&hit.kind!=='summit')since.push(hit.u-TRAIL.A[hit.kind].d);TRAIL.wipes(f,Math.min(v,...since),Math.min(SHOT-v,...until));return f}
 /* the quiet three share the attack for a step and the one for extra time */
 function calm(asp,t,p,mins,film,hold,hit){const D=film?DUR[kind]:mins*60,s=p*D,len=film?D/2:CALMSHOT;if(live(hit)&&p<1){const f=TRAIL.attack(hit.kind,hit.u,t,p,asp);f.pal=SAGA.PAL[{tide:'sea',drops:'petal',wind:'violet'}[kind]];TRAIL.wipes(f,hit.u,TRAIL.A[hit.kind].d-hit.u);return f}
  const n=Math.min(Math.floor(s/len),film?1:1e9),v=s-n*len,many=film?12:Math.max(1,Math.round(mins)),per=D/many,q={all:many,done:p>=1?many:Math.floor(s/per),u:p>=1?9:s%per,per,end:film?hold*4:p>=1?t-(top??=t):0,tick:film?p*30:Math.floor(s)+1-Math.pow(1-clamp((s%1)*4),3)};if(p<1)top=null;
  const f=CALM[kind](p,t,n,asp,q);if(kind==='drops'&&film&&q.done===0)q.u=9;TRAIL.wipes(f,Math.min(n?v:9,hit?hit.u-TRAIL.A[hit.kind].d:9),film&&n?9:len-v);return f}
 function ink(w,h,t,p,mins,film,hold,hit){if(!gfx.has())return false;gfx.size(w,h);gfx.paint((kind==='trail'?trail:calm)(w/h,t,p,mins,film,hold,hit));return true}
 function still(w,h,t,p,mins,film){if(cv.width!==w||cv.height!==h){cv.width=w;cv.height=h}const x=clamp(p)*(seq.n-1),i=Math.floor(x),a=seq.at(i),b=seq.at(i+1);if(!a)return false;let f=x-i;if(!film){/* like a ratchet: one click, then rest */const st=mins*60/(seq.n-1);f=clamp((f*st-(st-.5))/.5);f=f*f*(3-2*f)}const c=two,tall=w<h,z=(1+.012*Math.sin(t*.35))*(tall?w*1.14/1080:h*.97/1240),B=kind==='bloom'?1+.75*(1-Math.min(1,p*2.2))**2:1,W=1080*z*B,H=1240*z*B,x0=w/2-W/2+(tall?0:w*.215)+Math.sin(t*.23)*w*.003,y0=(tall?h*(kind==='bloom'?.595:.555):h*.52)-H/2+(B-1)*H*.05;c.globalAlpha=1;c.fillStyle=seq.bg;c.fillRect(0,0,w,h);c.imageSmoothingQuality='high';c.drawImage(a,x0,y0,W,H);if(f>0&&b){c.globalAlpha=f;c.drawImage(b,x0,y0,W,H);c.globalAlpha=1}
  /* the light moves slowly over it */c.globalCompositeOperation='color-dodge';const gx=w/2+Math.sin(t*.5)*w*.42,g=c.createRadialGradient(gx,y0+H*.45,0,gx,y0+H*.45,W*.42);g.addColorStop(0,'#3a2f5c');g.addColorStop(1,'#00000000');c.fillStyle=g;c.fillRect(0,0,w,h);c.globalCompositeOperation='source-over';return true}
 return{ready:gfx?.load||Promise.resolve(),lost:()=>gfx?gfx.gl.isContextLost():false,close(){gfx?.gl.getExtension('WEBGL_lose_context')?.loseContext();cv.width=cv.height=1},
  draw(w,h,o){const{p=0,mins=25,t=0,film=false,hold=0,F=[0,0]}=o,hit=o.hit||event(t,o);return two?still(w,h,t,p,mins,film):ink(w,h,t+20,p,mins,film,hold,hit)}}}
return{make,DUR,SEQ}})();

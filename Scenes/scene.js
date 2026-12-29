/* The picture behind a running timer. The app calls Scene.set with when the timer began and when it ends. */
const Scene=(()=>{let s=null,eng=null,cv=null,Q=1,slow=0,last=0,t0=0,drawn=0;
 const tell=m=>window.webkit?.messageHandlers?.scene?.postMessage(m);
 function open(kind){eng?.close();cv?.remove();cv=document.createElement('canvas');document.body.append(cv);eng=ENGINE.make(cv,kind);t0=performance.now();drawn=0;if(!eng)tell('failed')}
 function paint(now){const d=Math.min(devicePixelRatio||1,3)*Q,w=Math.max(2,Math.round(innerWidth*d)),h=Math.max(2,Math.round(innerHeight*d)),long=Math.max(1,s.end-s.start),p=Math.min(1,Math.max(0,(Date.now()+s.shift-s.start)/long));
  if(eng?.draw(w,h,{p,mins:long/60000,t:(now-t0)/1000,...(s.calm?{}:{end:s.end,steps:s.steps,finish:s.finish})})&&!drawn){drawn=now;cv.classList.add('on');tell('ready')}}
 function loop(now){requestAnimationFrame(loop);if(!s||!eng||document.hidden)return;if(eng.lost()){open(s.kind);return}
  const dt=now-last;if(s.calm&&drawn&&dt<20000)return;last=now;paint(now);
  /* a phone that cannot keep up gets a slightly softer picture, never a jerky one */
  if(!s.calm&&drawn&&now-drawn>2500){if(dt>21)slow++;else slow=Math.max(0,slow-.5);if(slow>45&&Q>.5){Q*=.86;slow=0}}}
 requestAnimationFrame(loop);
 return{/* kind, start and end in milliseconds, shift (the app's clock minus the phone's), calm (Reduce Motion),
    steps (how many are ticked), finish (he pressed Done) */
  set(n){const fresh=!s||s.kind!==n.kind;s={shift:0,calm:false,steps:0,finish:false,...n};if(fresh){Q=1;open(s.kind)}last=0},state:()=>({kind:s?.kind,drawn:!!drawn,Q,w:cv?.width,h:cv?.height})}})();

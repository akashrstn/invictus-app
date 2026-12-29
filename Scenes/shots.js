/* The shots, the attacks and the order they come in. */
const TRAIL=(()=>{const{add,sub,mul,mad,nrm,mix,lerp,cl,sm}=V,P=SAGA.PAL,SEC=x=>Math.max(0,x),PK=[-2,860,-10];
const ROUTE=[[40,158,-640],[40,149,-620],[40,145,-600],[40,141,-580],[40,137,-560],[40,134,-540],[40,133,-520],[40,134,-500],[40,136,-480],[40,141,-460],[40,148,-440],[40,158,-420],[40,174,-400],[36,192,-380],[36,199,-360],[36,210,-340],[36,227,-320],[36,244,-300],[36,266,-280],[36,292,-260],[36,322,-240],[28,348,-220],[28,381,-200],[28,418,-180],[28,457,-160],[8,495,-140],[8,540,-120],[0,593,-100],[0,660,-80],[0,720,-60],[0,783,-40],[0,835,-20],[-2,865,-10]];const spot=p=>{const x=mix(16,ROUTE.length-1,cl(p)),i=Math.min(ROUTE.length-2,Math.floor(x));return lerp(ROUTE[i],ROUTE[i+1],x-i)};
const pal=p=>p<.27?P.violet:p<.29?SAGA.pmix(P.violet,P.aqua,sm(.27,.29,p)):p<.655?P.aqua:p<.665?SAGA.pmix(P.aqua,P.rasp,sm(.655,.665,p)):P.rasp;
const hand=(t,a=.012)=>[a*(Math.sin(t*.61)+.6*Math.sin(t*1.13+1)),a*(Math.sin(t*.53+3)+.5*Math.sin(t*1.31+.4)),0];
/* t: a running clock. u: seconds into the shot. p: how much of the session has gone */
const S={
 foot(t,u,p,asp){const x=t*1.25,z=x%1000,tall=asp<1,sl=.10,e=hand(t);return{eye:add([-.95+.012*u,.55+z*sl,z-4.4+u*.02],e),at:[tall?.12:-1.35,1.62+z*sl,z],fov:tall?.86:.62,pose:walkPose(z,sl,{root:[0,z*sl,z]}),ground:{sl,org:[0,0,z],walked:1,fog:46},mt:{eye:[30,330+p*100,-1330],k:.3},moon:[-.36,.44,1],mr:.09}},
 side(t,u,p,asp){const x=t*1.25,z=x%1000,tall=asp<1,sl=.16;return{eye:add([-4.4,.75+z*sl,z+1.4-u*.02],hand(t)),at:[0,1.32+z*sl,z+(tall?.25:1.5)],fov:tall?.80:.56,pose:walkPose(z,sl,{root:[0,z*sl,z],wind:[.4,.5,-2.6]}),ground:{sl,org:[0,0,z],walked:1,fog:40},mt:{eye:[-950,190+p*200,180],k:.1},moon:[1,.30,.45],mr:.12,ddir:[.95,-.25]}},
 front(t,u,p,asp){const x=t*1.15,z=x%1000,tall=asp<1,sl=-.12;return{shift:-0.16,eye:add([.95-.01*u,.42+z*sl-.45,z+3.3],hand(t)),at:[tall?.0:.9,1.30+z*sl,z],fov:tall?.84:.60,pose:walkPose(z,-sl*.2,{root:[0,z*sl,z],wind:[1.7,.7,-1.6],spread:5}),ground:{sl,org:[0,0,z],fog:34},mt:{eye:[40,560,900],k:.1},moon:[.35,.42,-1],mr:.16,eyes:.8,L:[-.5,.6,.5]}},
 climb(t,u,p,asp){const c=t*.55,y=c*STEP%500,tall=asp<1;return{shift:-0.26,eye:add([1.95-.01*u,y+.05,-2.75],hand(t)),at:[tall?.12:-1.0,y+1.32,-.2],fov:tall?.88:.66,pose:cl_(c),ground:{wall:1,ext:6,org:[0,y+1,0],fog:26},L:[-.4,.6,-.7],mr:0,ddir:[-.5,-.9]}},
 over(t,u,p,asp){const c=t*.55,y=c*STEP%500,tall=asp<1;return{shift:-0.42,eye:add([-1.15,y+3.35+.01*u,-2.0],hand(t)),at:[tall?.05:.9,y+1.15,-.35],fov:tall?.80:.62,pose:cl_(c,{wind:[1.6,1.4,-2.0]}),ground:{wall:1,ext:7,org:[0,y,0],fog:16},mt:{eye:[200,900,-500],k:0},L:[-.5,.6,-.6],mr:0,eyes:0,ddir:[-.4,-.95]}},
 wide(t,u,p,asp){const tall=asp<1,k=1-.05*sm(0,30,u);return{eye:[0,0,0],at:[tall?.02:.24,.17,1],fov:(tall?.80:.60)*k,mt:{eye:[tall?20:120,310,-1360],k:0,mk:spot(p)},fx:()=>{const C=sub(spot(p),[tall?20:120,310,-1360]),k=1+.12*Math.sin(t*3);return[{k:4,C,X:[-34*k,0,0],Y:[0,58*k,0],al:1,over:1}]},moon:[tall?-.20:-.12,.47,1],mr:.085}},
 ridge(t,u,p,asp){const x=t*1.05,z=x%1000,tall=asp<1,sl=.42;return{shift:-0.1,eye:add([2.7,.25+z*sl,z-3.0+.01*u],hand(t)),at:[tall?.1:-1.0,1.42+z*sl,z+.2],fov:tall?.84:.62,pose:walkPose(z,sl,{root:[0,z*sl,z],wind:[2.4,.7,-1.4]}),ground:{sl,org:[0,0,z],walked:1,fog:30},mt:{eye:[260,520,-520],k:.2},moon:[-.65,.55,.8],mr:.13,ddir:[.9,.1]}}};
const cl_=(c,o)=>{const w=Math.floor(c*STEP/500)*500;const q=climbPose(c,()=>0,o);q.root=[0,q.root[1]-w,0];return q};
/* ---- the attacks. Each is a short scene of its own ---- */
const arc=(C,X,Y,a0,a1,r0,r1,g,al,sd=1)=>({k:0,C,X:nrm(X),Y:nrm(Y),A:[a0,a1,r0,r1],g,al,sd});
const flash=(u,a,d)=>u>=a&&u<a+d?1:0;
const A={
 /* one draw of the sword, and the mountain behind is cut in two */
 focus:{d:4.4,f(u,t,p,asp){const tall=asp<1,k=1-Math.pow(1-cl((u-1.02)/.16),3),pose=blend(POSE.iai,POSE.cut,k),W={mt:{eye:[60,330,-1180],k:.1,cp:(()=>{const n=nrm([.60,.80,0]);return[...n,n[0]*PK[0]+n[1]*610]})()},ground:{ext:40,fog:34},moon:[-.35,.45,1],mr:.12};
  if(u<.95)return{...W,key:'f1',eye:add([1.25-.25*u,.92,1.9-.2*u],hand(t)),at:[.05,1.02,.0],fov:tall?.66:.50,pose:{...POSE.iai,yaw:.15},eyes:sm(.25,.7,u)*1.1,burst:sm(.3,.9,u),bc:[.0,.10],text:'focus',tk:sm(.05,.5,u)*1.3,ddir:[.2,.9],mt:null,mr:0};
  if(u<1.75){const g=cl((u-1.0)/.20)*1.0;return{...W,key:'f1',eye:[1.1,.80,3.4],at:[tall?-.1:-.5,1.10,.0],fov:tall?.84:.62,pose:{...pose,yaw:.15},eyes:1,burst:1,bc:[0,0],mt:null,mr:0,fx:()=>[{...arc([-.05,1.10,.15],[.9,.0,.45],[-.45,.18,.9],-.5,3.0,.75,1.55,g,1-sm(1.45,1.75,u)),over:1},{...arc([-.05,1.10,.15],[.9,-.1,.45],[-.45,.40,.9],-.2,2.9,1.25,2.0,g,.9*(1-sm(1.4,1.7,u)),7),over:1}],neg:flash(u,1.08,.09),white:.9*flash(u,1.0,.035),shake:1-sm(1.0,1.6,u),mb:1-sm(1.0,1.35,u)}}
  const v=u-1.75,cut=sm(.10,.22,v),sl=Math.pow(cl((v-.45)/1.9),1.6);return{...W,key:'f2',eye:add([.6,.55,-4.2],mul(hand(t),1)),at:[tall?.05:-1.2,1.75,0],fov:tall?.80:.60,pose:{...POSE.cut,yaw:0},mt:{...W.mt,cut:cut*(1-.6*sm(1.2,2.6,v)),cutS:sl},fx:()=>v<.30?[{k:3,C:[0,2.6,8+v*150],X:[1.8+v*14,1.2+v*10,0],Y:[-.9-v*7,1.4+v*11,0],al:1}]:[],shake:(1-sm(.1,.9,v))*.9,white:.75*flash(v,.10,.05),neg:flash(v,.16,.07),burst:0}}},
 /* his shadow splits into many, and they strike as one */
 shadows:{d:4.6,f(u,t,p,asp){const tall=asp<1,W={ground:{ext:40,fog:26},mr:.14,moon:[.22,.40,-1],L:[-.4,.7,.5]};const cs=[];for(let i=0;i<14;i++){const s=i%2?1:-1,n=1+(i>>1),a=sm(.55+n*.10,1.15+n*.10,u),r=n*.78*a,back=-n*.55*a-(i%3)*.3*a;cs.push({p:[s*r,(i%5)*.0,back],ry:s*a*.10*n,s:1,d:.62*(1-0*a)})}
  if(u<2.35)return{...W,key:'s1',eye:add([.25,.50,4.3+u*.35],hand(t)),at:[0,1.18+(tall?.35:0),0],fov:tall?.86:.60,pose:{...blend(POSE.stand,POSE.point,sm(.1,.7,u))},clones:u>.55?cs.filter((c,i)=>u>.6+(1+(i>>1))*.10):[],eyes:1,burst:.0,text:'shadows',tk:sm(.1,.7,u)*1.3,neg:flash(u,.60,.07),ddir:[.1,.9]};
  if(u<2.85){const v=(u-2.35)/.5,e=v*v;return{...W,key:'s1',eye:[.15,.55,5.1],at:[0,1.2,0],fov:tall?.92:.66,pose:{...POSE.cut,root:[0,.1,e*4.2],yaw:.4},clones:cs.map((c,i)=>({...c,p:[c.p[0]*(1-e*.6),.25*Math.sin(i*2.1+v*3),c.p[2]+e*(5.5+i%3)]})),eyes:1,burst:1,mb:e,shake:.6,ddir:[0,.9]}}
  const v=u-2.85;const fx=[];for(let i=0;i<9;i++){const q=i*2.4+.3,g=cl((v-i*.045)/.13);if(g>0)fx.push({...arc([Math.sin(i*4)*.5,1.35+Math.cos(i*3)*.5,-.5],[Math.cos(q),Math.sin(q),0],[-Math.sin(q),Math.cos(q),.2],-.9,2.0,1.0+.2*(i%3),1.9+.35*(i%4),g*1.02,1-sm(.45+i*.05,.9+i*.05,v),i),over:1})}
  return{...W,key:'s3',eye:[0,.75,5.6-v*.3],at:[0,1.3,0],fov:tall?.90:.62,pose:{...POSE.cut,yaw:Math.PI+.5},ground:W.ground,clones:[],dark:.0,fx:()=>fx,burst:1-sm(.6,1.4,v),bc:[0,.05],neg:v<.5?(Math.floor(v/.07)%3===0?1:0):0,white:.9*flash(v,0,.04),shake:1-sm(.2,.8,v)}}},
 /* a storm of shadow gathers over the raised sword, then falls */
 star:{d:5.0,f(u,t,p,asp){const tall=asp<1,W={ground:{ext:44,fog:30},mr:0,ddir:[0,1],dsp:.35};
  if(u<2.2){const k=sm(0,.6,u);return{...W,key:'r1',eye:add([.75,.34,3.9],hand(t,.01+.012*u)),at:[0,1.72+(tall?.25:0),0],fov:tall?.98:.74,pose:blend(POSE.across,POSE.raise,k),eyes:1,glow:k,vort:sm(.4,1.8,u),bc:[-.02,tall?.62:.74],text:'star',tk:sm(.3,1.0,u)*1.3,ty:.07,shake:.25*u/2.2,neg:flash(u,.52,.06)}}
  if(u<2.75){const v=(u-2.2)/.55;return{...W,key:'r2',eye:[2.2,1.0,-15],at:[0,5.4,0],fov:tall?.98:.78,pose:{...POSE.raise},vort:1,bc:[-.05,.70],glow:1,fx:()=>[{k:2,C:[0,8.2,0],X:[2.3,0,0],Y:[0,8.4,0],g:cl(v*1.5),al:1,over:1}],shake:.5+v*.5,mb:.4}}
  const v=u-2.75;return{...W,key:'r3',eye:add([1.5,.62,5.0+v*.25],hand(t)),at:[tall?0:-.6,1.05,.2],fov:tall?.86:.62,pose:{...POSE.slam},eyes:1.1,crater:sm(0,.18,v)*1.0,burst:(1-sm(.9,1.9,v)),bc:[-.02,-.05],white:1-sm(.0,.14,v),neg:flash(v,.10,.13),shake:1.2*(1-sm(.1,1.0,v)),fx:()=>v<.5?[{k:2,C:[0,6,.6],X:[2.6*(1-v*1.6),0,0],Y:[0,6.4,0],g:1,al:1-sm(.15,.5,v),over:0}]:[]}}},
 /* swords of light hang in the sky, then rain down */
 rain:{d:4.8,f(u,t,p,asp){const tall=asp<1,h=n=>{const s=Math.sin(n*127.1+9.2)*43758.5;return s-Math.floor(s)},sw=[];for(let i=0;i<64;i++){const a=h(i)*6.283,r=1.7+7*Math.sqrt(h(i+50)),x=Math.cos(a)*r*(tall?.75:1.35),z=Math.sin(a)*r*.8-1.5,ap=.35+h(i+80)*1.1,f0=2.05+h(i+20)*1.25,y0=3.3+h(i+9)*4.4;if(u<ap)continue;const v=cl((u-f0)/.16),y=u<f0?y0+.06*Math.sin(t*2+i)-(.3*sm(f0-.3,f0,u)*-1):mix(y0,-.28,v*v);sw.push({p:[x,y,z],ry:h(i+3)*6,s:1.5*cl((u-ap)/.12)})}
  const land=u>2.1&&u<3.5;return{key:'n1',eye:add([-.7,.42,4.9-u*.08],hand(t)),at:[0,tall?2.35:2.0,0],fov:tall?1.08:.82,pose:blend(POSE.point,POSE.cut,sm(1.85,2.02,u)),swords:sw,ground:{ext:44,fog:34},moon:[.32,.72,-1],mr:.14,eyes:1,text:'rain',tk:sm(.2,.9,u)*1.3*(1-sm(1.8,2.0,u)),neg:flash(u,2.10,.07)||flash(u,2.62,.05),shake:land?.55:0,ddir:[0,land?-1:.6],dsp:land?.8:.12,glow:1,burst:0}}},
 /* he kneels, closes his eyes and feels everything on the mountain */
 sense:{d:4.4,f(u,t,p,asp){const tall=asp<1;return{key:'k1',eye:add([-2.1+u*.12,2.05-u*.05,4.3],hand(t)),at:[0,.92,0],fov:tall?.86:.60,pose:POSE.kneel,ring:cl((u-.5)/2.6)*1.05,ground:{ext:44,fog:36},moon:[.5,.35,-1],mr:.10,eyes:u>3.0?sm(3.0,3.2,u):0,text:'sense',tk:sm(.3,1.1,u)*1.3,neg:flash(u,.50,.06),ddir:[0,.8]}}},
 /* the summit */
 summit:{d:9,f(u,t,p,asp){const tall=asp<1,SM={mt:{eye:[-30,905,-150],k:.6,fog:1},moon:[.18,.36,1],mr:.20};
  if(u<3.4){const z=Math.min(u,2.6)*1.0;return{...SM,key:'m1',eye:add([-.9,1.0,-5.2+u*.12],hand(t)),at:[tall?.1:-1.1,1.55,1.2],fov:tall?.84:.60,pose:u<2.6?walkPose(z,.0,{root:[0,0,z],wind:[2.2,1.0,-.8]}):blend(walkPose(2.6,0,{root:[0,0,2.6],wind:[2.2,1.0,-.8]}),{...POSE.stand,root:[0,0,2.6],wind:[2.4,1.2,-.6]},sm(2.6,3.3,u)),ground:{ext:30,fog:9,flat:.8}}}
  if(u<4.5){const v=u-3.4;return{key:'m2',eye:[.10-.02*v,1.66,1.02-.10*v],at:[0,1.60,0],fov:tall?.52:.40,pose:{...POSE.throne,wind:[1.6,1.0,-.8]},eyes:sm(.25,.45,v)*1.25,burst:sm(.35,.6,v),bc:[0,0],mr:0,neg:flash(v,.42,.07),L:[-.6,.5,.3]}}
  const v=u-4.5;return{key:'m3',eye:add([.10,.30,3.35-.16*sm(0,9,v)],hand(t,.008)),at:[0,tall?1.36:1.18,0],fov:tall?.90:.72,pose:POSE.throne,eyes:1.2,glow:.5,burst:1,bc:[0,tall?.22:.25],mr:0,ground:{ext:40,fog:20},text:'summit',tk:sm(.5,1.5,v)*1.3,ty:tall?.055:.05,white:.95*(1-sm(0,.18,v)),shake:1-sm(0,.6,v),ddir:[.1,1],dsp:.16,dash:1}}}};
/* which shot is on during ordinary time */
const LIST=p=>p<.28?['foot','side','wide','front']:p<.66?['climb','wide','over']:['ridge','wide','front','side'];
/* what the preview shows: [seconds, shot, how far through the session] or an attack */
const FILM=[['foot',4.2,.02],['side',3.4,.12],['@focus'],['wide',3.0,.20],['climb',4.4,.36],['@shadows'],['over',3.2,.50],['@rain'],['wide',2.8,.62],['ridge',4.2,.74],['@star'],['front',3.4,.90],['@summit']];
let acc=0;const TL=FILM.map(e=>{const a=e[0][0]==='@',d=a?A[e[0].slice(1)].d:e[1],r={n:a?e[0].slice(1):e[0],a,d,p:e[2],s:acc};acc+=d;return r});const LENGTH=acc;TL.forEach((e,i)=>{if(e.a)e.p=TL[i-1].p});TL[TL.length-1].p=1;
const WIPE=.62;
const fin=(f,p,t,key)=>({pal:pal(p),T:t,key,...f,key:key+(f.key||'')});
const shot=(n,t,u,p,asp)=>fin(S[n](t,u,p,asp),p,t,n);
const attack=(n,u,t,p,asp)=>fin(A[n].f(Math.min(u,n==='summit'?1e9:A[n].d),t,p,asp),n==='summit'?1:p,t,'@'+n);
/* s: seconds into the preview */
const film=(s,asp,hold=0)=>{let i=TL.findIndex(e=>s<e.s+e.d);if(i<0)i=TL.length-1;const e=TL[i],u=s-e.s,f=e.a?attack(e.n,u+(i===TL.length-1?hold:0),s+20,e.p,asp):shot(e.n,s+20,u,mix(e.p,TL[i+1]?.p??1,u/e.d*.8),asp);f.key+=i;wipes(f,i?u:9,i<TL.length-1?e.d-u:9);return f};
const wipes=(f,a,b)=>{const h=WIPE/2;if(a<h)f.wipe=.5+a/WIPE;else if(b<h)f.wipe=.5-b/WIPE};
return{S,A,TL,LENGTH,LIST,shot,attack,film,wipes,spot,WIPE}})();

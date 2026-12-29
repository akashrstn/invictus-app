const ED=[47.0, 48.3, 47.2, 46.3, 47.1, 47.2, 46.8, 47.0, 44.5, 34.0, 37.2, 39.1, 38.1, 38.3, 39.2, 37.9, 36.3, 36.8, 37.3, 37.9, 37.8, 31.6, 30.1, 31.5, 30.3, 27.6, 28.8, 31.7, 32.6, 38.0, 39.9, 47.3, 48.0, 50.3, 51.4, 40.0, 39.5, 44.9, 34.7, 33.6, 35.0, 35.3, 34.3, 34.4, 34.0, 33.3, 35.2, 38.3, 39.5, 40.5, 41.6, 40.9, 40.4, 42.1, 43.2, 42.8, 42.9, 42.1, 39.8, 39.4, 40.7, 41.0, 41.4, 42.1, 40.7, 38.8, 39.2, 39.7, 39.4, 39.8, 39.5, 37.0, 35.6, 36.1, 36.2, 36.7, 38.1, 37.5, 35.4, 34.8, 34.5, 33.3, 33.1, 32.4, 28.9, 25.2, 22.9, 20.4, 18.5, 18.6, 17.7, 15.2, 14.1, 13.8, 13.3, 14.7, 17.1, 17.2, 19.0, 29.9, 30.6, 30.2, 25.4, 21.2, 21.1, 21.6, 22.4, 22.2, 23.6, 26.8, 28.2, 28.4, 29.1, 30.6, 40.3, 42.5, 42.9, 43.6, 36.0, 33.4, 30.7, 31.0, 34.1, 36.5, 39.8, 50.3, 54.9, 54.1, 54.8, 49.2, 45.2, 44.1, 43.4, 41.1, 38.9, 39.1, 39.4, 39.4, 40.6, 40.7, 38.9, 38.4, 39.4, 39.7, 40.5, 42.0, 41.1, 39.2, 39.2, 39.4, 39.5, 41.3, 42.6, 41.4, 40.5, 40.7, 40.0, 39.9, 40.9, 39.7, 36.6, 34.3, 31.9, 29.1, 28.5, 28.8, 30.1, 32.4, 37.9, 37.1, 37.0, 39.3, 40.9, 40.6, 40.8, 40.6, 39.3, 37.5, 30.9, 28.2, 27.8, 28.0, 26.9, 26.0, 27.8, 29.7, 35.7, 44.4, 44.6, 42.8, 42.2, 43.6, 44.0, 43.9, 44.4, 43.4, 41.7, 42.5, 44.4, 45.3];
/* A small film: real photographs with depth, one animated climber, and a camera. */
const FILM=(()=>{const {mix,cl,sm}=Climber,TAU=Math.PI*2;
const HEAD=`#version 300 es
precision highp float;precision highp int;
float h1(vec2 p){p=fract(p*vec2(123.34,456.21));p+=dot(p,p+45.32);return fract(p.x*p.y);}
float ns(vec2 p){vec2 i=floor(p),f=fract(p);f=f*f*(3.-2.*f);return mix(mix(h1(i),h1(i+vec2(1,0)),f.x),mix(h1(i+vec2(0,1)),h1(i+vec2(1,1)),f.x),f.y);}
float fb(vec2 p){return ns(p)*.5+ns(p*2.1+3.)*.27+ns(p*4.3+9.)*.15;}
vec3 g3(vec3 a,vec3 b,vec3 c,float g){return g<1.?mix(a,b,g):mix(b,c,g-1.);}
vec3 rp(vec3 a,vec3 b,vec3 c,float t){return t<.5?mix(a,b,t*2.):mix(b,c,t*2.-1.);}
uniform float T;uniform vec2 R;`;
const VS=HEAD+`layout(location=0) in vec2 q;out vec2 s;uniform vec4 Q;uniform vec3 K;void main(){vec2 p=q*.5+.5;s=p;if(K.z>.5){s=K.z>1.5?p:vec2(p.x,1.-p.y);gl_Position=vec4(q,0,1);return;}
 vec2 a=K.y<-1.5?Q.xy+vec2(p.x*Q.z+(1.-p.y)*K.x,(1.-p.y)*Q.w):Q.xy+p*Q.zw;gl_Position=vec4(a.x*2.-1.,1.-a.y*2.,0,1);}`;
const FS={
shot:`in vec2 s;out vec4 o;uniform sampler2D A,D;uniform vec4 V;uniform vec2 P;uniform float g,mode,ex;
void main(){vec2 u=V.xy+(s-.5)*V.zw;float z=texture(D,u).r;vec2 w=u+P*(z-.55);z=texture(D,w).r;w=u+P*(z-.55);z=texture(D,w).r;vec3 c=texture(A,w).rgb;vec2 n=vec2(w.x*V.z/V.w*R.y/R.x,w.y);n=w*vec2(1.,1.3);
 float L=dot(c,vec3(.3,.59,.11));
 if(mode<1.5){float sky=1.-smoothstep(.10,.30,z);vec3 dn=rp(vec3(.07,.11,.36),vec3(.55,.48,.80),vec3(1.,.83,.88),clamp(L*1.12,0.,1.)),dy=rp(vec3(.01,.06,.20),vec3(.23,.50,.86),vec3(1.,1.,1.),clamp(L*1.25-.03,0.,1.));
  float h=smoothstep(0.,.36,w.y);dn=mix(dn,mix(vec3(.20,.24,.62),vec3(1.,.70,.80),h),sky);dy=mix(dy,mix(vec3(.02,.13,.52),vec3(.42,.74,1.),h),sky);
  vec3 ds=c*1.04;vec2 gp=floor(w*vec2(520.,372.)),gf=fract(w*vec2(520.,372.))-.5;float st=h1(gp);float tw=.6+.4*sin(T*(1.+st*2.)+st*90.);ds+=sky*step(.988,st)*exp(-dot(gf,gf)*(30.+st*20.))*(1.-smoothstep(.06,.26,w.y))*tw*vec3(.95,.97,1.);
  c=g3(ds,dn,dy,g);float mi=smoothstep(.42,.75,fb(vec2(w.x*5.-T*.02,w.y*9.+T*.006)))*smoothstep(.40,.72,w.y);c=mix(c,g3(vec3(.20,.42,.86),vec3(.86,.72,.90),vec3(.80,.90,1.),g),mi*.38);}
 else{
  if(mode>3.5){float cm=smoothstep(.115,.15,z)*(1.-smoothstep(.21,.28,z));vec2 f=vec2(.026,.0015);float a=fract(T*.022),b=fract(T*.022+.5);vec3 c1=texture(A,w-f*(a-.5)*1.).rgb,c2=texture(A,w-f*(b-.5)).rgb;float z1=texture(D,w-f*(a-.5)).r,z2=texture(D,w-f*(b-.5)).r;c1=mix(c1,c,smoothstep(.24,.3,z1));c2=mix(c2,c,smoothstep(.24,.3,z2));c=mix(c,mix(c1,c2,abs(a*2.-1.)),cm);
   float wi=smoothstep(.46,.78,fb(vec2(w.x*4.-T*.028,w.y*8.-T*.01)))*smoothstep(.17,.27,w.y)*(1.-smoothstep(.30,.50,w.y))*(1.-smoothstep(.55,.66,z));c=mix(c,vec3(.93,.96,1.),wi*.55);}
  float land=smoothstep(.2,.36,z);float cs=smoothstep(.47,.74,fb(n*vec2(2.6,3.4)+vec2(-T*.02,T*.004)));c*=mix(vec3(1.),vec3(.60,.72,.90),cs*land*(mode>2.5?.55:.28));
  if(mode<2.5){float mi=smoothstep(.45,.8,fb(vec2(w.x*4.-T*.016,w.y*10.)))*smoothstep(.40,.50,w.y)*(1.-smoothstep(.54,.62,w.y));c=mix(c,vec3(1.,.88,.90),mi*.45);}
  vec2 gp=floor(w*vec2(1500.,2000.));float gt=h1(gp);c+=step(.9972,gt)*pow(.5+.5*sin(T*1.7+gt*4000.),10.)*smoothstep(.55,.85,L)*smoothstep(.6,.85,z)*.5;
 }
 o=vec4(c*ex,1);}`,
ground:`in vec2 s;out vec4 o;uniform sampler2D A;uniform float g,asp,tn,off,px0,y0,sc,near,lod;
void main(){float x=(s.x*asp-px0)/sc,y=(s.y-y0)/sc+x*tn;vec2 u=vec2((x+off)/1700.,y/234.);vec4 m=texture(A,vec2(u.x,clamp(u.y,.002,.995)),lod);float al=u.y<0.?0.:m.a;if(u.y>.995)al=1.;
 float d=clamp(u.y,0.,1.4),v=m.r;v=pow(v,1.25);vec3 sn=g3(mix(vec3(.012,.035,.20),vec3(.17,.36,.80),v),mix(vec3(.16,.17,.46),vec3(1.,.80,.88),v),mix(vec3(.05,.17,.48),vec3(.97,.985,1.),v),g);
 vec3 rk=g3(vec3(.010,.016,.060)+v*vec3(.16,.26,.85),vec3(.05,.04,.11)+v*vec3(.40,.30,.42),vec3(.03,.035,.055)+v*vec3(.62,.64,.70),g);vec3 c=mix(sn,rk,m.b);c+=m.g*g3(vec3(.34,.38,.85),vec3(.35,.18,.20),vec3(.10,.10,.10),g)*(1.-near);
 c*=mix(1.,g3(vec3(.30),vec3(.55),vec3(.70),g).x,smoothstep(.15,1.1,d));c=mix(c,c*g3(vec3(.35,.4,.6),vec3(.5,.45,.6),vec3(.45,.52,.68),g),near);
 float gust=smoothstep(.55,.85,fb(vec2(u.x*26.-T*1.6,u.y*7.)))*exp(-abs(y-6.)/14.)*(1.-near);c=mix(c,g3(vec3(.45,.55,1.),vec3(1.,.9,.95),vec3(1.),g),gust*.5);
 o=vec4(c*al,al);}`,
man:`in vec2 s;out vec4 o;uniform sampler2D A;uniform vec3 rim;uniform vec2 rd;uniform float al,sh;void main(){vec4 c=texture(A,s);if(sh>.5){float a=textureLod(A,s,2.).a*al*(1.-smoothstep(.2,1.,1.-s.y)*.5);o=vec4(vec3(.03,.10,.26)*a,a);return;}float b=textureLod(A,s+rd,1.2).a,b2=textureLod(A,s+rd*3.,2.6).a;float r=c.a*(pow(1.-b,1.5)*.85+pow(1.-b2,2.)*.30);c.rgb+=rim*r;o=c;}`,
glow:`in vec2 s;out vec4 o;uniform float an,al;uniform vec3 tint;void main(){vec2 p=(s-.5)*2.;float l=length(p);float c=cos(an),d=sin(an);vec2 q=vec2(p.x*c+p.y*d,p.y*c-p.x*d);float cone=smoothstep(0.,.05,q.x)*exp(-pow(abs(q.y)/(.03+q.x*.30),2.)*1.6)*pow(max(0.,1.-l),1.6);float hal=exp(-l*l*900.)*1.5+exp(-l*l*60.)*.20;o=vec4(tint*(cone*.55+hal)*al*(1.-smoothstep(.85,1.,l)),0.);}`,
snow:``,
fin:`in vec2 s;out vec4 o;uniform sampler2D A,B;uniform float m,bl,wh,asp;
vec3 px(sampler2D t,vec2 u){vec3 c=texture(t,u).rgb,b=textureLod(t,u,4.).rgb*.40+textureLod(t,u,5.5).rgb*.35+textureLod(t,u,7.).rgb*.25;vec3 h=max(b-.55,0.);c+=h*h*bl;return c;}
void main(){vec3 c=px(A,s);if(m>0.){vec3 d=px(B,s);float e=smoothstep(0.,1.,m);c=mix(c,d,e);c+=.10*sin(e*3.1416)*max(c,d);}
 vec2 p=(s-.5)*vec2(min(asp,1.3),1.);c*=1.-.34*smoothstep(.30,.95,length(p));c=mix(c,c*c*(3.-2.*c),.20);c=mix(c,1.-exp(-(c-.72)/.30)*.28,step(.72,c));c+=wh;c+=(h1(s*R+fract(T*7.13)*91.)-.5)*.022;o=vec4(c,1);}`};
const VP=HEAD+`layout(location=0) in vec2 q;uniform float asp,cnt,amt;out float al;out float bk;void main(){float i=float(gl_VertexID),r=h1(vec2(i,1.3)),r2=h1(vec2(i,7.7)),r3=h1(vec2(i,3.1));float z=.25+r*r*1.6;bk=z;vec2 p=vec2(r2*1.4+T*(.028+.05*z)*-1.+.02*sin(T*.7+r*40.),r3*1.2+T*(.018+.04*z)+.012*sin(T*.9+r2*30.));p=fract(p);al=amt*(z>1.35?.13:.62)*smoothstep(0.,.06,p.x)*smoothstep(1.,.94,p.x)*smoothstep(0.,.05,p.y)*smoothstep(1.,.9,p.y);gl_Position=vec4(p.x*2.-1.,1.-p.y*2.,0,1);gl_PointSize=max(1.6,(z>1.35?z*9.:z*2.6)*R.y/900.);}`;
const FP=HEAD+`in float al;in float bk;out vec4 o;uniform vec3 tint;void main(){float l=length(gl_PointCoord-.5)*2.;float a=(bk>1.35?1.-smoothstep(.35,1.,l):exp(-l*l*3.2))*al;o=vec4(tint*a,a);}`;
/* paths are in photo pixels; k is how tall a 180 cm climber is there */
const PIC={s1:{w:4000,h:2860},s2:{w:3264,h:4896},s3:{w:4451,h:3741,dy:625},s4:{w:2677,h:3840}};
const PATH={s2:{h:165,p:[[1050,3476],[1400,3440],[1800,3370],[2000,3337],[2170,3322],[2400,3324],[2560,3330]]},s2w:{h:104,p:[[620,2792],[1000,2790],[1400,2741],[1800,2736],[2200,2721],[2600,2691]]},s3:{h:128,p:[[4000,2112],[3900,2012],[3750,1903],[3600,1832],[3400,1803],[3200,1797],[3000,1802],[2800,1806],[2600,1792],[2450,1778],[2300,1800]]},s4:{h:78,p:[[2640,2602],[2400,2630],[2200,2640],[2000,2616],[1850,2566],[1720,2500],[1640,2418],[1600,2345]]}};
const walk=(p,t)=>{const L=[0];for(let i=1;i<p.length;i++)L.push(L[i-1]+Math.hypot(p[i][0]-p[i-1][0],p[i][1]-p[i-1][1]));const d=cl(t)*L[L.length-1];let i=0;while(i<p.length-2&&L[i+1]<d)i++;const f=(d-L[i])/(L[i+1]-L[i]),q=j=>p[cl(j,0,p.length-1)],h=(a,b,c,e,t)=>.5*((2*b)+(c-a)*t+(2*a-5*b+4*c-e)*t*t+(3*b-a-3*c+e)*t*t*t);const at=f=>[0,1].map(k=>h(q(i-1)[k],q(i)[k],q(i+1)[k],q(i+2)[k],f)),a=at(f),b=at(Math.min(1,f+.02)),c=at(Math.max(0,f-.02));return{x:a[0],y:a[1],dx:b[0]-c[0],dy:b[1]-c[1]}};
function make(cv,base='',o={}){const gl=cv.getContext('webgl2',{alpha:false,antialias:false,powerPreference:'high-performance',preserveDrawingBuffer:!!o.keep});if(!gl)return null;
 const pr=(v,f)=>{const p=gl.createProgram();for(const[t,s]of[[gl.VERTEX_SHADER,v],[gl.FRAGMENT_SHADER,f]]){const x=gl.createShader(t);gl.shaderSource(x,s);gl.compileShader(x);if(!gl.getShaderParameter(x,gl.COMPILE_STATUS))console.error(gl.getShaderInfoLog(x));gl.attachShader(p,x)}gl.linkProgram(p);const u={};return(q)=>{gl.useProgram(p);for(const k in q){const l=u[k]??=gl.getUniformLocation(p,k),v=q[k];if(l===null)continue;if(k==='A'||k==='B'||k==='D')gl.uniform1i(l,v);else if(typeof v==='number')gl.uniform1f(l,v);else gl['uniform'+v.length+'fv'](l,v)}}};
 const Q={};for(const k in FS)if(FS[k])Q[k]=pr(VS,HEAD+FS[k]);Q.pts=pr(VP,FP);
 const vao=gl.createVertexArray();gl.bindVertexArray(vao);gl.bindBuffer(gl.ARRAY_BUFFER,gl.createBuffer());gl.bufferData(gl.ARRAY_BUFFER,new Float32Array([-1,-1,1,-1,-1,1,1,1]),gl.STATIC_DRAW);gl.enableVertexAttribArray(0);gl.vertexAttribPointer(0,2,gl.FLOAT,false,0,0);
 const tex=(wr)=>{const t=gl.createTexture();gl.bindTexture(gl.TEXTURE_2D,t);for(const[k,v]of[[gl.TEXTURE_MIN_FILTER,gl.LINEAR],[gl.TEXTURE_MAG_FILTER,gl.LINEAR],[gl.TEXTURE_WRAP_S,wr||gl.CLAMP_TO_EDGE],[gl.TEXTURE_WRAP_T,gl.CLAMP_TO_EDGE]])gl.texParameteri(gl.TEXTURE_2D,k,v);return t};
 const an=gl.getExtension('EXT_texture_filter_anisotropic'),X={},J={};
 /* only the shots on screen, and the next one, stay in the graphics memory */
 const get=n=>J[n]??=new Promise(ok=>{const im=new Image();im.onload=async()=>{let src=im;try{src=await createImageBitmap(im,{premultiplyAlpha:'none',colorSpaceConversion:'none'})}catch{}if(!J[n])return ok();const t=tex(n==='ground'?gl.REPEAT:0);gl.pixelStorei(gl.UNPACK_PREMULTIPLY_ALPHA_WEBGL,false);gl.texImage2D(gl.TEXTURE_2D,0,gl.RGBA,gl.RGBA,gl.UNSIGNED_BYTE,src);gl.generateMipmap(gl.TEXTURE_2D);gl.texParameteri(gl.TEXTURE_2D,gl.TEXTURE_MIN_FILTER,gl.LINEAR_MIPMAP_LINEAR);if(an)gl.texParameterf(gl.TEXTURE_2D,an.TEXTURE_MAX_ANISOTROPY_EXT,4);src.close?.();X[n]=t;ok()};im.onerror=ok;im.src=base+n+'.webp'});
 const need=ids=>{const w=ids.flatMap(i=>i==='s1'?['s1','s1d','ground']:[i,i+'d']);for(const n in J)if(!w.includes(n)&&n!=='ground'){if(X[n])gl.deleteTexture(X[n]);delete X[n];delete J[n]}return Promise.all(w.map(get))},has=i=>X[i]&&X[i+'d']&&(i!=='s1'||X.ground);
 const fbo=()=>{const t=tex(),f=gl.createFramebuffer();return{t,f,w:0,h:0}},FB=[fbo(),fbo()];const size=(b,w,h)=>{if(b.w===w&&b.h===h)return;b.w=w;b.h=h;gl.bindTexture(gl.TEXTURE_2D,b.t);gl.texImage2D(gl.TEXTURE_2D,0,gl.RGBA8,w,h,0,gl.RGBA,gl.UNSIGNED_BYTE,null);gl.texParameteri(gl.TEXTURE_2D,gl.TEXTURE_MIN_FILTER,gl.LINEAR_MIPMAP_LINEAR);gl.bindFramebuffer(gl.FRAMEBUFFER,b.f);gl.framebufferTexture2D(gl.FRAMEBUFFER,gl.COLOR_ATTACHMENT0,gl.TEXTURE_2D,b.t,0)};
 const mc=document.createElement('canvas'),mx=mc.getContext('2d',{willReadFrequently:false}),mt=tex();
 const bind=(...t)=>t.forEach((x,i)=>{gl.activeTexture(gl.TEXTURE0+i);gl.bindTexture(gl.TEXTURE_2D,x)});let W=0,H=0,asp=1,T=0;
 const FULL={Q:[0,0,1,1],K:[0,-1,1]},quad=(p,q)=>{p({T,R:[W,H],...q});gl.bindVertexArray(vao);gl.drawArrays(gl.TRIANGLE_STRIP,0,4)};
 /* draws the climber to a small canvas at exactly the size it is shown */
 function man(ph,cm,o){const S=Math.max(cm*H,.02)*(cm*H<.35?2:1),w=Math.ceil(190*S),h=Math.ceil(225*S);if(mc.width!==w||mc.height!==h){mc.width=w;mc.height=h}mx.setTransform(1,0,0,1,0,0);mx.clearRect(0,0,w,h);mx.setTransform(S*(o.flip?-1:1),0,0,S,w/2,h-25*S);const r=Climber.draw(mx,ph,o);if(o.breath!==undefined){for(let i=0;i<5;i++){const a=((o.breath-i*.05)%1+1)%1;if(a<.55){const u=a/.55;mx.globalAlpha=.16*(1-u)*Math.min(1,u*6);const g=mx.createRadialGradient(0,0,0,0,0,1);g.addColorStop(0,'#dfe8ff');g.addColorStop(1,'#dfe8ff00');mx.save();mx.translate(r.mouth[0]+6+u*10-u*u*26+i*2,r.mouth[1]-u*13+Math.sin(i*2.1)*3);mx.scale(6+u*17,5+u*13);mx.fillStyle=g;mx.beginPath();mx.arc(0,0,1,0,TAU);mx.fill();mx.restore()}}mx.globalAlpha=1}
  gl.activeTexture(gl.TEXTURE0);gl.bindTexture(gl.TEXTURE_2D,mt);gl.pixelStorei(gl.UNPACK_PREMULTIPLY_ALPHA_WEBGL,true);gl.texImage2D(gl.TEXTURE_2D,0,gl.RGBA,gl.RGBA,gl.UNSIGNED_BYTE,mc);gl.generateMipmap(gl.TEXTURE_2D);gl.texParameteri(gl.TEXTURE_2D,gl.TEXTURE_MIN_FILTER,gl.LINEAR_MIPMAP_LINEAR);gl.pixelStorei(gl.UNPACK_PREMULTIPLY_ALPHA_WEBGL,false);
  return{...r,box:[190*cm,225*cm]}}
 const hand=(t,a)=>[a*(Math.sin(t*.61)+.6*Math.sin(t*1.13+1)+.3*Math.sin(t*2.3+2)),a*(Math.sin(t*.53+3)+.5*Math.sin(t*1.31+.4)+.3*Math.sin(t*2.1))];
 const snow=(amt,tint)=>{gl.bindVertexArray(vao);Q.pts({T,R:[W,H],asp,amt,tint});gl.drawArrays(gl.POINTS,0,90)};
 /* one shot. a: {id, g (time of day), q (how far along), tau (seconds since the cut), d (distance walked, cm)} */
 function shot(b,a){gl.bindFramebuffer(gl.FRAMEBUFFER,b.f);gl.viewport(0,0,W,H);gl.disable(gl.BLEND);const tall=asp<1,hd=hand(a.tau+a.seed,.0009);
  if(a.id==='s1'){const P=PIC.s1,hh=(tall?.965:Math.min(.86,.92*P.w/P.h/asp))*(1-.035*sm(0,40,a.tau)),ww=hh*asp*P.h/P.w,cx=cl(mix(.26,.66,a.q)+a.tau*.0016,ww/2+.01,.99-ww/2),cy=tall?hh/2+.005:Math.min(.985-hh/2,.17+hh/2);bind(X.s1,X.s1d);quad(Q.shot,{...FULL,A:0,D:1,V:[cx+hd[0],cy+hd[1],ww,hh],P:[-a.tau*.0012,0],g:a.g,mode:1,ex:1});gl.enable(gl.BLEND);gl.blendFunc(gl.ONE,gl.ONE_MINUS_SRC_ALPHA);
   const cm=(tall?.262:.40)/180*(1+.05*sm(0,40,a.tau)),tn=.205,px=(tall?.47:.60)*asp-hd[0]*2,yy=(tall?.735:.80)+hd[1]*3,ph=a.d/Climber.stride;let e=0;for(let i=-3;i<=3;i++){const n=ED.length,x=((a.d+i*14)/1700*n%n+n)%n,j=x|0;e+=mix(ED[j],ED[(j+1)%n],x-j)/7}const y0=yy-(e-4)*234/550*cm;
   const m=man(ph,cm,{slope:tn,sil:.93-a.g*.05,dark:a.g<1?'#04060f':'#141a30',breath:a.g<1.4?a.tau/3.1:undefined});const bx=[px/asp-m.box[0]/2/asp,yy-m.box[1]+25*cm,m.box[0]/asp,m.box[1]];bind(mt);const r3=(p,q,r)=>p.map((v,i)=>a.g<1?mix(v,q[i],a.g):mix(q[i],r[i],a.g-1));quad(Q.man,{A:0,Q:bx,K:[0,-1,0],rim:r3([.50,.46,.98],[1,.62,.76],[.85,.93,1]),rd:[-.7/190,-1.0/225],al:1,sh:0});
   const lamp=[px+m.lamp[0]*cm,yy+m.lamp[1]*cm];
   bind(X.ground);quad(Q.ground,{...FULL,A:0,g:a.g,asp,tn,off:a.d,px0:px,y0,sc:cm,near:0,lod:0});
   if(a.g<.9){gl.blendFunc(gl.ONE,gl.ONE);const r=170*cm;quad(Q.glow,{Q:[(lamp[0]-r)/asp,lamp[1]-r,2*r/asp,2*r],K:[0,-1,0],an:m.dir+.30,al:(1-a.g/.9)*.62,tint:[.80,.92,1]});gl.blendFunc(gl.ONE,gl.ONE_MINUS_SRC_ALPHA)}
   quad(Q.ground,{...FULL,A:0,g:a.g,asp,tn:tn*1.1,off:a.d*1.7+500,px0:px,y0:tall?.93:.985,sc:cm*2.1,near:1,lod:4.2});snow(.9,r3([.75,.80,1],[1,.93,.96],[1,1,1]))}
  else{const P=PIC[a.id],key=a.id==='s2'&&!tall?'s2w':a.id,pt=PATH[key],w=walk(pt.p,a.q),dy=P.dy||0,z=sm(0,46,a.tau);let v;
   if(a.id==='s2')v=tall?[mix(1720,1860,a.q),2560-z*20,4380-z*330]:[1632,2262+z*20,Math.min(2050,3200/asp)-z*110];if(a.id==='s3')v=tall?[mix(3300,2580,a.q),1290+z*60,3560-z*260]:[mix(2420,2150,a.q),1440+z*40,Math.min(2900,4300/asp)-z*150];if(a.id==='s4')v=tall?[mix(1870,1650,a.q),1890+z*40,3640-z*260]:[1338,1960+z*20,Math.min(3000,2620/asp)-z*90];
   const hh=v[2]/P.h,ww=v[2]*asp/P.w,cx=cl(v[0]/P.w,ww/2+.006,.994-ww/2)+hd[0],cy=cl((v[1]+dy)/P.h,hh/2+.004,.996-hh/2)+hd[1],pa=[mix(-.011,.011,cl(a.tau/46)),mix(.004,-.004,cl(a.tau/46))];bind(X[a.id],X[a.id+'d']);quad(Q.shot,{...FULL,A:0,D:1,V:[cx,cy,ww,hh],P:pa,g:2,mode:+a.id[1],ex:1});gl.enable(gl.BLEND);gl.blendFunc(gl.ONE,gl.ONE_MINUS_SRC_ALPHA);
   const zf=a.id==='s2'?.62:.62,sx=((w.x/P.w-pa[0]*(zf-.55)-cx)/ww+.5)*asp,sy=((w.y+dy)/P.h-pa[1]*(zf-.55)-cy)/hh+.5,cm=pt.h/v[2]/180,flip=w.dx<0,sl=cl(-w.dy/Math.max(1,Math.abs(w.dx)),-.5,1),m=man(a.d/Climber.stride,cm,{slope:sl,flip,sil:a.id==='s2'?.55:.5,dark:'#0a1226'});bind(mt);
   const sd=a.id==='s4'?[-.62,.9]:a.id==='s3'?[-.35,.25]:[.0,.0];const bw=m.box[0]/asp,by=sy+4*cm;if(sd[1]){const ln=m.box[1]*(a.id==='s4'?2.4:.55),kx=(a.id==='s4'?-.80*ln:-.9*ln)/asp;quad(Q.man,{A:0,Q:[sx/asp-bw/2-kx*.11,sy-ln*.11,bw,ln],K:[kx,-2,0],rim:[0,0,0],rd:[0,0],al:.55,sh:1})}
   quad(Q.man,{A:0,Q:[sx/asp-bw/2,by-m.box[1]+25*cm,bw,m.box[1]],K:[0,-1,0],rim:a.id==='s2'?[.7,.35,.38]:[.45,.5,.6],rd:[(flip?1:-1)*-1.2/190,-1.6/225],al:1,sh:0});snow(a.id==='s4'?.55:.7,[1,1,1])}
  gl.disable(gl.BLEND);gl.bindTexture(gl.TEXTURE_2D,b.t);gl.generateMipmap(gl.TEXTURE_2D)}
 return{gl,need,has,
  /* a, b: shots; m: how far the dissolve from a to b has gone */
  draw(w,h,t,a,b,m,x={}){if(cv.width!==w||cv.height!==h){cv.width=w;cv.height=h}W=w;H=h;asp=w/h;T=t;FB.forEach(f=>size(f,w,h));shot(FB[0],a);if(m>0&&b)shot(FB[1],b);gl.bindFramebuffer(gl.FRAMEBUFFER,null);gl.viewport(0,0,w,h);gl.disable(gl.BLEND);bind(FB[0].t,FB[1].t);quad(Q.fin,{Q:[0,0,1,1],K:[0,-1,2],A:0,B:1,m:b?m:0,bl:x.bloom??.9,wh:x.white||0,asp})}}}
const LEN={};for(const k in PATH){let l=0,p=PATH[k].p;for(let i=1;i<p.length;i++)l+=Math.hypot(p[i][0]-p[i-1][0],p[i][1]-p[i-1][1]);LEN[k]=l*180/PATH[k].h}
return{make,PATH,LEN}})();

/* Tide and Drops: one full-screen picture each, worked out on the graphics chip at the screen's own sharpness. */
const LIQ=(()=>{const HEAD=`#version 300 es
precision highp float;precision highp int;in vec2 s;out vec4 o;uniform float T,k,asp,mv,sh;uniform vec2 R,F;uniform sampler2D A,B;
float h1(vec2 p){p=fract(p*vec2(123.34,456.21));p+=dot(p,p+45.32);return fract(p.x*p.y);}
float ns(vec2 p){vec2 i=floor(p),f=fract(p);f=f*f*(3.-2.*f);return mix(mix(h1(i),h1(i+vec2(1,0)),f.x),mix(h1(i+vec2(0,1)),h1(i+vec2(1,1)),f.x),f.y);}
float fb(vec2 p){return ns(p)*.5+ns(p*2.1+3.)*.27+ns(p*4.3+9.)*.15;}
`;
const TIDE=HEAD+`
float lvl(float x,float t){float w=sin(x*3.1+t*1.05)*.0075+sin(x*6.7-t*1.5+1.)*.0036+sin(x*13.-t*2.3)*.0013+(ns(vec2(x*5.-t*.7,t*.3))-.5)*.009;return w*(1.+2.2*sh)+sh*.02*sin(x*4.+t*5.);}
vec3 sky(vec2 p,float hz){ /* p in heights, y down; hz: where the horizon sits */
 float S=max(asp*3005./2602.*1.0,.92);vec2 q=vec2((p.x-asp*.5)/(S*2602./3005.)+.5,.8786+(p.y-hz)/S);float sea=smoothstep(.8786,.8800,q.y);
 float d=max(q.y-.8786,0.);vec2 r=vec2((ns(vec2(q.x*30./(1.+d*20.),d*900./(1.+d*30.)-T*.7))-.5),(ns(vec2(q.x*22.+T*.1,d*700./(1.+d*30.)-T*.8))-.5))*d*.55*sea;
 vec3 c=texture(A,vec2(q.x,min(q.y,.995))+r).rgb;vec3 up=texture(A,vec2(q.x+r.x*2.,.8786-d*3.2-abs(r.y)*3.)).rgb;c=mix(c,up*vec3(.78,.72,.98),sea*.55);
 float gl=pow(ns(vec2(q.x*160./(1.+d*26.),d*2600./(1.+d*40.)-T*1.6)),9.)*sea*exp(-(q.x-.55)*(q.x-.55)*9.);return c+gl*vec3(1.,.72,.85)*1.6;}
vec3 reef(vec2 p,float dp){ /* anchored to the bottom, drifting slowly */
 float H=max(1.10,asp/1.7778*1.03);vec2 q=vec2(.5+(asp<1.?-.195:.0)+(p.x-asp*.5)/(H*1.7778)*1.,1.-(1.-p.y)/H+(k-.5)*.0);
 q.y=q.y*.985+.012*(1.-k)-.0;q.x+=.006*sin(T*.05);float up=1.-smoothstep(.0,.6,q.y);vec2 w=vec2(sin(q.y*26.+T*.9)+sin(q.y*11.-T*.6+q.x*9.),cos(q.x*21.+T*.8))*.0011*(1.+up*2.);
 vec3 c=texture(B,clamp(q+w,.002,.998)).rgb;
 vec2 u=vec2((q.x-.50),q.y+.16);float an=atan(u.x,u.y);float ray=fb(vec2(an*9.+T*.05,T*.09))*fb(vec2(an*21.-T*.07,T*.05+4.));ray=smoothstep(.10,.34,ray)*exp(-q.y*2.1);c+=ray*vec3(.25,.75,.95)*.55;
 vec2 cp=q*vec2(26.,40.);float ca=1.-abs(ns(cp+vec2(T*.5,T*.3))-ns(cp*1.1-vec2(T*.4,-T*.35)))*3.2;c+=pow(max(ca,0.),7.)*smoothstep(.58,.85,q.y)*vec3(.35,.65,.55)*.30*max(c.g,.1)*3.;
 c=mix(c,c*vec3(.35,.85,1.05)+vec3(.0,.05,.09),.42);return c;}
void main(){vec2 p=vec2(s.x*asp,s.y);float lv=mix(.965,.115,k)+.0;float y0=lv+lvl(p.x,T);float d=p.y-y0;
 vec3 c;float px=1./R.y;
 float hz=lv-.052-.045*k;vec3 ab=sky(p,hz);
 /* the near water bulging towards the lens, just above the line */
 float bl=smoothstep(-.050,-.0,d);vec3 nb=sky(vec2(p.x+(ns(p*vec2(14.,60.)+T*.6)-.5)*.05,hz+.012+(p.y-hz)*.35),hz);ab=mix(ab,nb*vec3(.70,.72,1.02),bl*.75);
 vec3 be=vec3(0);if(d>-.02){float e=exp(-d*26.);vec2 rf=vec2((ns(vec2(p.x*8.+T*.4,d*60.))-.5)*.10,.0)*e;be=reef(p+rf,d);
  /* underside of the surface: a rippling mirror that fades with depth */
  float un=smoothstep(.11,.0,d);float rip=ns(vec2(p.x*9.+T*.5,d*150./(1.+d*40.)-T*.9))*.6+ns(vec2(p.x*23.-T*.6,d*260./(1.+d*40.)+T))*.4;be=mix(be,mix(vec3(.0,.22,.46),vec3(.45,.95,1.),smoothstep(.32,.75,rip)),un*.62);be+=vec3(.5,.35,.75)*exp(-d*70.)*.35*(k);}
 c=mix(ab,be,smoothstep(-px,px,d));
 /* the meniscus: dark band, then a bright lip */
 float men=exp(-(d-.0045)*(d-.0045)*69000.);c=mix(c,vec3(.01,.09,.20),men*.72);float lip=exp(-(d+.0016)*(d+.0016)*590000.);float lit=.45+.55*ns(vec2(p.x*7.-T*.8,T*.3));c+=lip*lit*vec3(1.,.88,1.)*.85;c+=exp(-(d-.011)*(d-.011)*160000.)*vec3(.2,.7,.85)*.35*lit;
 /* bubbles and drifting specks */
 for(int i=0;i<3;i++){float f=float(i);vec2 g=vec2(p.x*(9.+f*6.),(p.y+T*(.012+.008*f))*(9.+f*6.));vec2 id=floor(g);vec2 q=fract(g)-.5;float r=h1(id+f*17.);q-=(vec2(h1(id+3.),h1(id+8.))-.5)*.7;float rr=.02+.05*r*r;float a=smoothstep(rr,rr*.4,length(q))*step(.72,r);c+=a*smoothstep(.0,.05,d)*vec3(.55,.9,1.)*(.20+.15*sin(T+r*40.));}
 vec2 v=(s-.5)*vec2(min(asp,1.3),1.);c*=1.-.40*smoothstep(.32,.95,length(v));c*=mix(1.,.80,smoothstep(.36,.0,s.y)*(1.-smoothstep(.0,.02,d)));c+=(h1(s*R+fract(T*7.1)*90.)-.5)*.02;o=vec4(c,1);}`;
/* Drops: a glassy ball of time. Once a minute a drop pulls away and joins the pool below. */
const DROPS=HEAD+`
uniform float dr,ry;
float smin(float a,float b,float r){float h=max(r-abs(a-b),0.)/r;return min(a,b)-h*h*h*r/6.;}
vec3 C,DP;float RB,RD,PL;
float map(vec3 p){vec3 q=p-C;float w=.020*sin(q.x*3.1+T*1.1)*sin(q.y*2.7-T*.8)*sin(q.z*3.3+T*.6)+.010*sin(q.y*6.-T*1.7+q.x*4.);float str=mv*.10*sin(T*9.)*exp(-dr*3.);q.y*=1.+str;q.xz*=1.-str*.5;
 float d=length(q)-RB-w*(RB+.3);if(RD>.001)d=smin(d,length((p-DP)*vec3(1.,mix(.86,1.,smoothstep(.45,.8,dr)),1.))-RD,mix(.55,.02,smoothstep(.30,.42,dr)));
 float rr=length(p.xz-DP.xz);float wv=.012*sin(p.x*4.+T*.9)*sin(p.z*3.6-T*.7)+ry*.10*sin(rr*11.-dr*26.)*exp(-rr*1.5)*smoothstep(.0,.2,rr)+ry*.0;float pl=p.y-PL-wv;return smin(d,pl*.85,.16);}
vec3 env(vec3 d){vec3 c=mix(vec3(.010,.006,.035),vec3(.035,.010,.10),d.y*.5+.5);
 float a=smoothstep(.20,.62,dot(d,normalize(vec3(-.85,.42,-.15))));c+=a*a*vec3(1.6,.10,.75);
 a=smoothstep(.30,.72,dot(d,normalize(vec3(.90,.10,-.25))));c+=a*vec3(.05,.55,1.75);
 a=smoothstep(.55,.80,dot(d,normalize(vec3(.1,.95,.25))));c+=a*vec3(.95,.85,1.5)*1.5;
 a=smoothstep(.0,.8,dot(d,normalize(vec3(.1,-.55,.85))));c+=a*vec3(.30,.03,.85)*.8;
 float st=smoothstep(.030,.0,abs(d.x+.42-d.y*.10))*smoothstep(-.2,.1,d.y)*smoothstep(.9,.6,d.y)*step(d.z,.1);c+=st*vec3(1.6,1.4,1.8);
 float s2=smoothstep(.018,.0,abs(d.x-.55))*smoothstep(-.4,.0,d.y)*smoothstep(.8,.4,d.y)*step(d.z,.1);c+=s2*vec3(.8,1.4,1.9);return c;}
vec3 nor(vec3 p,float e){vec2 h=vec2(e,-e);return normalize(h.xyy*map(p+h.xyy)+h.yyx*map(p+h.yyx)+h.yxy*map(p+h.yxy)+h.xxx*map(p+h.xxx));}
vec3 film(float c,float th){return .5+.5*cos(6.2831*(th*c*vec3(1.,1.22,1.48)+vec3(.02,.20,.52)));}
vec3 shade(vec2 f){vec3 ro=vec3(0.,.28,-5.2),rd=normalize(vec3(f,2.15));float t=2.,d;vec3 p;bool hit=false;for(int i=0;i<72;i++){p=ro+rd*t;d=map(p);if(d<.0012*t){hit=true;break;}t+=d*.86;if(t>14.)break;}
 vec3 bg=vec3(.006,.004,.020)+vec3(.16,.025,.34)*exp(-dot(f-vec2(0.,.12),f-vec2(0.,.12))*1.3*2.2)*.55+vec3(.02,.08,.30)*exp(-dot(f-vec2(.45,-.3),f-vec2(.45,-.3))*3.)*.6;if(!hit)return bg;
 vec3 n=nor(p,.0022);
 float pool=smoothstep(PL+.16,PL+.05,p.y);if(pool>.99){vec3 r=reflect(rd,n);float f=.06+.94*pow(clamp(1.+dot(rd,n),0.,1.),4.);vec3 e=env(r)*.75;vec3 oc=p-C;float b=dot(oc,r),q=b*b-dot(oc,oc)+RB*RB;if(RB>0.&&q>0.&&b<0.){vec3 m=normalize(oc+r*(-b-sqrt(q)));float g=1.-max(dot(-r,m),0.);vec3 x=mix(vec3(.75,.05,.80),vec3(.08,.20,1.2),smoothstep(-.5,.6,m.x));e=x*(.10+1.5*pow(clamp(g,0.,1.),2.2))+env(reflect(r,m))*(.25+g*.6)+env(refract(r,m,.75))*.45;e+=film(1.-g,1.6)*pow(clamp(g,0.,1.),2.5)*.5;}
  float dd=length(p.xz-C.xz);vec3 deep=mix(vec3(.012,.006,.05),vec3(.10,.02,.30),exp(-dd*dd*.35));vec3 c=mix(deep,e,clamp(f+.10,0.,1.));c+=vec3(.40,.20,1.)*pow(max(dot(r,normalize(vec3(-.35,.75,.45))),0.),40.)*.35;c+=vec3(.55,.10,.75)*exp(-dd*dd*.9)*.10*(1.-k);return mix(c,bg,smoothstep(5.8,10.,t));}
 float co=max(dot(-rd,n),0.);float fr=.035+.965*pow(max(1.-co,0.),5.);vec3 rf=env(reflect(rd,n));
 float th=1.5+.55*fb(p.xy*1.6+T*.08)+.35*p.y;vec3 fi=film(co,th);
 /* through the liquid, a little apart for each colour */
 vec3 tr;float len=0.;for(int j=0;j<3;j++){float io=j==0?.735:j==1?.752:.770;vec3 r=refract(rd,n,io);vec3 q=p-n*.02;float l=0.;for(int i=0;i<16;i++){float m=-map(q+r*l);l+=max(m,.03);if(m<.004)break;}q+=r*l;vec3 n2=-nor(q,.01);vec3 r2=refract(r,n2,1.33);if(dot(r2,r2)<.1)r2=reflect(r,n2);vec3 e=env(r2);tr[j]=e[j];len=l;}
 vec3 ab=exp(-len*vec3(.38,1.05,.16));vec3 body=mix(vec3(.55,.02,.75),vec3(.05,.10,.95),smoothstep(-.9,1.,p.x+n.x*.4));vec3 c=tr*ab*1.15+body*(1.-ab)*(.20+.35*max(n.y,0.)+.25*pow(max(1.-co,0.),2.));
 /* ink turning slowly inside, and a few bubbles caught in it */
 {vec3 r=refract(rd,n,.752);float cs=cos(T*.07),sn=sin(T*.07);vec3 ink=vec3(0.);for(int j=0;j<4;j++){vec3 q=(p+r*len*(float(j)+.6)/4.6-C)/max(RB,.2);q.xz=mat2(cs,sn,-sn,cs)*q.xz;vec2 u=q.xy*1.15+q.z*vec2(.8,-.5)+float(j)*.37;float a=fb(u*1.3+vec2(T*.03,-T*.045));float b=fb(u*1.7+a*2.6+vec2(-T*.02,T*.03));float d=smoothstep(.32,.74,b)*smoothstep(1.02,.45,length(q));float e=pow(1.-min(abs(b-.47)*4.,1.),2.)*smoothstep(1.,.5,length(q));
  ink+=d*mix(vec3(1.35,.04,.50),vec3(.02,.55,1.5),smoothstep(-.45,.45,q.x+q.y*.5+a*.6-.3))*.34+e*mix(vec3(1.3,.35,.9),vec3(.25,1.2,1.5),a)*.15;}
  c+=ink*smoothstep(.02,.5,co)*smoothstep(.0,.5,len);
  vec2 bu=(p.xy-C.xy)/max(RB,.2)*7.+r.xy*2.;bu.y-=T*.10;vec2 bi=floor(bu);float bh=h1(bi+3.);vec2 bf=fract(bu)-.5-.28*vec2(h1(bi+9.)-.5,h1(bi+17.)-.5);float bs=.05+.10*fract(bh*37.),bd=length(bf);if(bh>.80)c+=(smoothstep(bs,bs*.86,bd)*smoothstep(bs*.55,bs,bd)*.55+smoothstep(bs*.30,0.,length(bf+bs*vec2(.4,-.4)))*1.5)*vec3(.7,.9,1.3)*smoothstep(.35,.8,co);}
 c=mix(c,rf*(.55+fi*1.1),clamp(fr+.12,0.,1.));c+=fi*fi*pow(max(1.-co,0.),2.2)*.42*vec3(1.,.55,1.1);
 float sp=pow(max(dot(reflect(rd,n),normalize(vec3(-.45,.75,-.5))),0.),260.);c+=sp*vec3(3.);c=mix(c,bg,smoothstep(6.5,12.,t));return c;}
void main(){vec2 f=(s-.5)*vec2(asp,-1.)*2.;float z=asp<1.?1.0:.90;f*=z;f.y+=asp<1.?.02:.0;f.x-=asp<1.?.0:.34*asp;
 RB=mix(1.02,.0,0.)*pow(max(1.-k,0.),.3333)*(asp<1.?.80:.86);if(k>.995)RB=-.2;PL=mix(-1.62,-1.02,k)+(asp<1.?-.10:.18);C=vec3(F.x*.12,(asp<1.?.24:.52)+.035*sin(T*.7),F.y*.0);
 float g=smoothstep(.0,.42,dr);float fall=max(dr-.38,0.)/.30;DP=vec3(C.x*.6,mix(C.y-RB+.12,C.y-RB-.30,g*g)-fall*fall*1.9*step(.38,dr),0.);RD=dr>0.&&dr<.9?.17*smoothstep(.0,.25,dr):0.;if(DP.y<PL-.25)RD=0.;
 vec3 c=shade(f);if(sh>.5){vec2 e=.5/R.y*vec2(1.,1.)*2.*z;c=(c+shade(f+e*vec2(.5,.5)))*.5;}
 c=c/(1.+max(max(c.r,c.g),c.b)*.28);c=pow(max(c,0.),vec3(.86));vec2 v=(s-.5)*vec2(min(asp,1.3),1.);c*=1.-.35*smoothstep(.35,.95,length(v));c+=(h1(s*R+fract(T*7.1)*90.)-.5)*.018;o=vec4(c,1);}`;
const VS=`#version 300 es
layout(location=0) in vec2 q;out vec2 s;void main(){s=vec2(q.x*.5+.5,.5-q.y*.5);gl_Position=vec4(q,0,1);}`;
function make(cv,kind,base='',o={}){const gl=cv.getContext('webgl2',{alpha:false,antialias:false,powerPreference:'high-performance',preserveDrawingBuffer:!!o.keep});if(!gl)return null;const p=gl.createProgram();for(const[t,s]of[[gl.VERTEX_SHADER,VS],[gl.FRAGMENT_SHADER,kind==='tide'?TIDE:DROPS]]){const x=gl.createShader(t);gl.shaderSource(x,s);gl.compileShader(x);if(!gl.getShaderParameter(x,gl.COMPILE_STATUS))console.error(gl.getShaderInfoLog(x));gl.attachShader(p,x)}gl.linkProgram(p);gl.useProgram(p);
 gl.bindBuffer(gl.ARRAY_BUFFER,gl.createBuffer());gl.bufferData(gl.ARRAY_BUFFER,new Float32Array([-1,-1,1,-1,-1,1,1,1]),gl.STATIC_DRAW);gl.enableVertexAttribArray(0);gl.vertexAttribPointer(0,2,gl.FLOAT,false,0,0);const U={};
 const load=kind==='tide'?Promise.all(['tsky','treef'].map((n,i)=>new Promise(ok=>{const im=new Image();im.onload=()=>{const t=gl.createTexture();gl.activeTexture(gl.TEXTURE0+i);gl.bindTexture(gl.TEXTURE_2D,t);gl.texImage2D(gl.TEXTURE_2D,0,gl.RGBA,gl.RGBA,gl.UNSIGNED_BYTE,im);gl.generateMipmap(gl.TEXTURE_2D);gl.texParameteri(gl.TEXTURE_2D,gl.TEXTURE_MIN_FILTER,gl.LINEAR_MIPMAP_LINEAR);gl.texParameteri(gl.TEXTURE_2D,gl.TEXTURE_WRAP_S,gl.MIRRORED_REPEAT);gl.texParameteri(gl.TEXTURE_2D,gl.TEXTURE_WRAP_T,gl.CLAMP_TO_EDGE);ok()};im.src=base+n+'.webp'}))):Promise.resolve();
 return{gl,load,draw(w,h,u){if(cv.width!==w||cv.height!==h){cv.width=w;cv.height=h}gl.viewport(0,0,w,h);const q={k:0,T:0,mv:0,sh:0,dr:0,ry:0,F:[0,0],...u,R:[w,h],asp:w/h};for(const n in q){const l=U[n]??=gl.getUniformLocation(p,n);if(l===null)continue;Array.isArray(q[n])?gl.uniform2fv(l,q[n]):gl.uniform1f(l,q[n])}gl.uniform1i(U.A??=gl.getUniformLocation(p,'A'),0);gl.uniform1i(U.B??=gl.getUniformLocation(p,'B'),1);gl.drawArrays(gl.TRIANGLE_STRIP,0,4)}}}
return{make}})();

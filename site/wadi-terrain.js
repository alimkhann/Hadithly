const cliffs = [
  [-11.9,-13.8,7.6,6.3,10.2,-.11,1.02],
  [-8.45,-17.4,3.9,3.4,7.9,.25,.92],
  [-15.1,-6.3,6.4,5.4,6.8,-.27,.84],
  [12.3,-20.1,8.2,6.8,11.5,-.22,1],
  [8.6,-17.6,4.35,3.2,5.55,.45,.83],
  [17.5,-11.6,5.1,5.2,8.8,-.15,.86],
  [-17.7,-30,10.1,8.4,10.8,.42,.82],
  [16.8,-38,10.0,6.8,11.8,-.24,.77],
  [-10.0,-41,6.2,4.7,7.5,-.32,.72],
  [7.15,-47,5.2,4.9,7.7,.16,.73],
  [-5.65,-58,5.75,5.2,5.6,.08,.66],
  [2.75,-71,5.2,5.5,4.2,-.25,.64],
];

const palette = {
  rockShadow: [.38,.27,.48],
  rockMid: [.75,.39,.32],
  rockLight: [1,.60,.35],
  dustShadow: [.32,.22,.36],
  dustLight: [.85,.49,.36],
};

const tau = Math.PI * 2;
const clamp = (n,lo=0,hi=1) => Math.max(lo, Math.min(hi,n));
const linear = n => n <= .04045 ? n / 12.92 : ((n+.055)/1.055)**2.4;
const mix = (a,b,t) => a+(b-a)*t;
const fract = x => x-Math.floor(x);
const sunlight = (x,y,z) => clamp(-.52*x+.36*y+.78*z);
const cospow = (a,p) => Math.sign(a)*Math.abs(a)**p;
const s = (a,b,n) => {
  const t = clamp((n-a)/(b-a));
  return t*t*(3-2*t);
};

function random(seed) {
  return () => {
    seed = (seed + 0x6d2b79f5) | 0;
    let n = Math.imul(seed ^ (seed >>> 15),seed | 1);
    n ^= n + Math.imul(n ^ (n >>> 7),n | 61);
    return ((n ^ (n >>> 14)) >>> 0) / 4294967296;
  };
}

function sand(x,z) {
  const edge = s(2,16,Math.abs(x+.4*Math.sin(z*.18)));
  const ridge = .17*Math.sin(x*.61+z*.285)+.12*Math.cos(x*.37-z*.62);
  const wind = z*.17+x*.26+.64*Math.sin(x*.52);
  const dune = (.20+.56*edge)*(Math.sin(wind)+.17*Math.sin(2*wind+.35)+.052*Math.sin(3*wind-.44));
  const drift = .36*Math.sin(x*.14-z*.216)+.23*Math.sin(x*.28+z*.34);
  const grain = ripple(x,z);
  const streak = .030*(Math.sin(grain)+.24*Math.sin(2*grain));
  return -.38 + .55*drift + edge*.61+ridge+dune+streak;
}

function ripple(x,z) {
  return z*4.7+x*1.6+1.1*Math.sin(x*.74-z*.34)+.26*Math.sin(z*1.5+x*.4);
}

function strata(theta,t,seed) {
  return fract(t*29 + .24*Math.sin(theta*2.0+seed) + .11*Math.cos(theta*6.0-seed*.4));
}

function ledge(bed) {
  return s(.19,.30,bed)*(1-s(.36,.72,bed));
}

function sandstone(theta,t,seed) {
  const bedding = theta*.4+seed*7.4;
  const cuts = .036*Math.cos(theta*17+seed+3*t)+.024*Math.sin(theta*27-seed*.74+2*t);
  const joints = -.062*Math.cos(theta*11+seed*.65+t*.7)**14;
  const stripes = .016*Math.sin(t*111+bedding)+.006*Math.sin(t*237+1.7*bedding);
  const exposed = .023*ledge(strata(theta,t,seed));
  const shelves = .034*Math.sin(t*25+seed*.7)+.024*Math.sin(t*52+theta*1.9);
  const outline = 1+.105*Math.sin(3*theta+seed)+.080*Math.cos(5*theta-.7*seed)+.04*Math.sin(8*theta+seed*.6);
  const taper = 1.16-.33*t-.11*s(.77,1,t)+.10*Math.exp(-t*7);
  return outline*(taper+cuts+joints+stripes+shelves+exposed);
}

function cliffPoint(out,theta,t,cap,phase,rx,rz,height) {
  const co=Math.cos(theta),si=Math.sin(theta);
  const radius=cap*sandstone(theta,t,phase);
  out[0]=rx*(cospow(co,.64)*radius+(t-.37)*.10*Math.cos(phase));
  out[2]=rz*(cospow(si,.67)*radius+(t-.37)*.13*Math.sin(phase));
  const skyline=.94+.092*Math.sin(theta*2.0+phase)+.064*Math.cos(theta*3.0-phase)+.036*Math.sin(theta*9+phase);
  out[1]=height*t*mix(.99,skyline,s(.20,1,t));
}

export function generateTerrain({quality='high'}={}) {
  const high=quality==='high';
  const cliffPoints=high?52400:21300;
  const sandPoints=high?23000:9150;
  const stones=high?5100:2400;
  const count=cliffPoints+sandPoints+stones;
  const positions=new Float32Array(count*3);
  const colors=new Float32Array(count*3);
  const normals=new Float32Array(count*3);
  const emission=new Float32Array(count);
  const sizes=new Float32Array(count);
  const seeds=new Float32Array(count);
  const rng=random(0xf937ac);
  let cursor=0;

  function point(x,y,z,from,to,t,light,size,nx,ny,nz,edge) {
    const i=cursor*3;
    positions[i]=x; positions[i+1]=y; positions[i+2]=z;
    const grit=.89+rng()*.16;
    const ln=Math.hypot(nx,ny,nz)||1;
    normals[i]=nx/ln; normals[i+1]=ny/ln; normals[i+2]=nz/ln;
    emission[cursor]=edge;
    for(let k=0;k<3;k++) colors[i+k]=linear(clamp(mix(from[k],to[k],clamp(t))*light*grit));
    sizes[cursor]=size;
    seeds[cursor]=rng();
    cursor++;
  }

  const cliffWeights=[1.21,.67,.84,1.25,.76,.74,.75,.64,.50,.52,.37,.26];
  const weight=cliffWeights.reduce((sum,n)=>sum+n,0);
  for(let c=0;c<cliffs.length;c++) {
    const [cx,cz,rx,rz,height,yaw,air]=cliffs[c];
    const cross=Math.cos(yaw);
    const swing=Math.sin(yaw);
    const ground=sand(cx,cz)-.35;
    const phase=31.7+rng()*22.7;
    const total=c===cliffs.length-1 ? cliffPoints-cursor : Math.round(cliffPoints*cliffWeights[c]/weight);
    const p=[0,0,0],dTheta=[0,0,0],dHeight=[0,0,0];
    for(let n=0;n<total;n++) {
      const theta=tau*rng();
      const top=rng()<.13;
      let t=top ? .986+rng()*.014 : .017+.981*Math.pow(rng(),1.16);
      if(!top&&rng()<.22) {
        const bed=strata(theta,t,phase);
        t=clamp(t+(.30-bed+(rng()-.5)*.17)/29,.013,.997);
      }
      const cap=top?Math.sqrt(rng()):1;
      cliffPoint(p,theta,t,cap,phase,rx,rz,height);
      const x=cx+p[0]*cross-p[2]*swing+(rng()-.5)*.05;
      const z=cz+p[0]*swing+p[2]*cross+(rng()-.5)*.05;
      const y=ground+p[1]+.011*Math.sin(x*8+z*7);
      let nx,ny,nz;
      if(top) {
        nx=.19*Math.cos(theta+phase);
        ny=.98;
        nz=.16*Math.sin(theta-phase);
      } else {
        cliffPoint(dTheta,theta+.012,t,cap,phase,rx,rz,height);
        cliffPoint(dHeight,theta,t+.004,cap,phase,rx,rz,height);
        const tx=dTheta[0]-p[0],ty=dTheta[1]-p[1],tz=dTheta[2]-p[2];
        const hx=dHeight[0]-p[0],hy=dHeight[1]-p[1],hz=dHeight[2]-p[2];
        const nxLocal=hy*tz-hz*ty, nzLocal=hx*ty-hy*tx;
        nx=nxLocal*cross-nzLocal*swing;
        ny=hz*tx-hx*tz;
        nz=nxLocal*swing+nzLocal*cross;
        const len=Math.hypot(nx,ny,nz)||1;
        nx/=len;ny/=len;nz/=len;
      }
      const bed=strata(theta,t,phase);
      const edge=ledge(bed);
      const exposed=s(.56,.92,edge);
      const sector=.50+.31*Math.sin(theta*4+phase)+.16*Math.cos(theta*7+t*13);
      const mineral=.48+.21*Math.sin(t*108+phase*.14+.45*Math.sin(theta*4))+.12*Math.sin(t*211+phase)-.09*Math.cos(t*51+theta);
      const direct=sunlight(nx,ny,nz);
      const warm=clamp(.18+.62*direct+.15*mineral);
      const near=z>-30;
      const distant=mix(.79,1,s(-67,-17,z));
      const rim=Math.max(exposed*.83,s(.89,.995,t)*(.58+.18*sector))*
        s(.29,.73,direct)*s(.29,.76,sector)*mix(.20,1,s(-54,-11,z));
      point(x,y,z,palette.rockShadow,warm>.56?palette.rockLight:palette.rockMid,
        warm>.56 ? warm-.20 : warm*.69,
        air*distant*(.71+mineral*.21+direct*.16+rim*.12),
        (near?.78:.69)+rng()*.46+(exposed>.65?.13:0),nx,ny,nz,clamp(rim));
    }
  }

  for(let n=0;n<sandPoints;n++) {
    const range = 1.6 + 80*Math.pow(rng(),1.16);
    const z=12-range;
    const x=(rng()-.5)*2*(1.25+range*.80);
    const y=sand(x,z)+(rng()-.5)*.032;
    const grain=ripple(x,z);
    const nx=(sand(x-.035,z)-sand(x+.035,z))/.070;
    const nz=(sand(x,z-.035)-sand(x,z+.035))/.070;
    const direct=sunlight(nx,1,nz);
    const crest=s(.70,.99,Math.cos(grain))*s(.32,.77,.55+.28*Math.sin(z*.71+x*.42));
    const hue=.39+.14*Math.sin(grain)+.16*Math.sin(x*.35+z*.16)+.07*Math.sin(z*.93-x*.50)+.12*direct;
    const foot=(Math.abs(x)>4 ? .88 : .76)+.14*Math.sin(z*.31+x*.27);
    const fall=mix(.63,1,s(-67,2,z));
    const distant=range>28;
    point(x,y,z,palette.dustShadow,palette.dustLight,hue,foot*fall,
      (distant?.65:.76)+rng()*.48,nx,1,nz,crest*s(.30,.67,direct)*.33);
  }

  const banks=[
    [-2.7,5.5,.72,.44,.19], [3.05,6.1,1.4,.3,.32], [-4.35,3.5,1.58,.72,.43],
    [4.65,1.85,2.2,1.15,.55], [-5.2,-2.5,1.65,1.1,.77], [5.65,-4.35,2.26,1.24,.64],
    [-7.7,-10.1,2.7,1.76,1.15],[-3.8,-11.0,1.5,1.45,.49],
    [7.4,-13.3,2.25,.95,1.38],[2.95,-11.75,.59,.49,.40],
    [1.3,-18.2,.92,.53,.44],[-5.5,-27.8,2.3,1.4,1.11],
    [6.9,-29.4,2.8,1.45,1.12],[-1.85,-31.3,1.31,1.46,.48],
  ];
  for(let n=0;n<stones;n++) {
    const [cx,cz,rx,rz,height]=banks[n%banks.length];
    const theta=tau*rng();
    const t=Math.pow(rng(),.92);
    const roll=cospow(Math.sin(theta),.72);
    const wing=cospow(Math.cos(theta),.58);
    const rock=(1-.57*t)*(1+.18*Math.sin(theta*3.0+cx)+.12*Math.cos(theta*7.0+cz))+.05*Math.sin(t*41+theta);
    const x=cx+rx*wing*rock;
    const z=cz+rz*roll*rock;
    const y=sand(x,z)+height*t*(1+.20*Math.sin(theta*2+cx))+.015;
    const nx=Math.cos(theta)/rx,ny=.45+t*.63,nz=Math.sin(theta)/rz;
    const direct=sunlight(nx,ny,nz);
    const perch=ledge(strata(theta,t,cx));
    const light=.65+.15*t+.14*direct+.09*Math.sin(t*56+theta);
    point(x,y,z,palette.rockShadow,palette.rockLight,.32+.18*t+.15*direct,light,
      .77+rng()*.50,nx,ny,nz,perch*s(.47,.79,direct)*.51);
  }
  return {positions,colors,sizes,seeds,normals,emission};
}

export { cliffs, sand };

const svgNS='http://www.w3.org/2000/svg';
const reduced=matchMedia('(prefers-reduced-motion: reduce)');
const systemColors=matchMedia('(forced-colors: active)');
const traces=new WeakMap();
let tabFocus=false;

document.addEventListener('keydown',event=>{
  if(event.key==='Tab')tabFocus=true;
},true);
document.addEventListener('pointerdown',()=>{tabFocus=false;},true);
export const isTabFocus=()=>tabFocus;

function perimeter(width,height){
  const inset=.5;
  const x=width-inset,y=height-inset;
  const r=Math.min(width,height)/2-inset;
  const l=inset+r,t=inset+r;
  const start=l-r*Math.SQRT1_2;
  const arc=(a,b)=>`A${r},${r} 0 0 1 ${a},${b}`;
  return `M${start},${start} ${arc(l,inset)} H${x-r} ${arc(x,t)} V${y-r}
    ${arc(x-r,y)} H${l} ${arc(inset,y-r)} V${t} ${arc(start,start)} Z`;
}

function edge(control,kind){
  let byKind=traces.get(control);
  if(!byKind){byKind=new Map();traces.set(control,byKind);}
  let trace=byKind.get(kind);
  if(!trace){
    const svg=document.createElementNS(svgNS,'svg');
    svg.classList.add('glass-edge-trace');
    svg.dataset.edge=kind;
    svg.setAttribute('aria-hidden','true');
    svg.setAttribute('focusable','false');
    const paths=[1,-1].map(direction=>{
      const path=document.createElementNS(svgNS,'path');
      path.setAttribute('pathLength','100');
      svg.append(path);
      return {path,direction};
    });
    control.append(svg);
    trace={svg,paths,motions:[]};
    byKind.set(kind,trace);
  }
  const {offsetWidth:width,offsetHeight:height,clientWidth,clientHeight,clientLeft,clientTop}=control;
  if(Math.min(width,height)<4)return;
  Object.assign(trace.svg.style,{
    insetInlineStart:`-${clientLeft}px`,insetBlockStart:`-${clientTop}px`,
    inlineSize:`calc(100% + ${width-clientWidth}px)`,
    blockSize:`calc(100% + ${height-clientHeight}px)`
  });
  trace.svg.setAttribute('viewBox',`0 0 ${width} ${height}`);
  const outline=perimeter(width,height);
  for(const {path} of trace.paths)path.setAttribute('d',outline);
  return trace;
}

function play(trace,frames,duration){
  const from=trace.paths.map(({path})=>{
    const style=getComputedStyle(path);
    return {
      amount:Math.abs(parseFloat(style.strokeDashoffset))||0,
      opacity:Number(style.opacity)
    };
  });
  trace.motions.forEach(animation=>animation.cancel());
  trace.motions=trace.paths.map(({path,direction},i)=>path.animate(
    frames(from[i]).map(({amount,...values})=>({strokeDashoffset:amount*direction,...values})),
    {duration,fill:'both'}
  ));
}

export function focusGlassEdge(control,on){
  if(systemColors.matches||!control.animate)return;
  if(!on&&!traces.get(control)?.has('focus'))return;
  const trace=edge(control,'focus');
  if(!trace)return;
  control.toggleAttribute('data-edge-focus',on);
  play(trace,from=>on
    ? [from,{amount:50,opacity:1}]
    : [from,{amount:96,opacity:from.opacity,offset:.87},{amount:100,opacity:0}],
  reduced.matches?0:350);
}

export function signalGlassError(control){
  if(systemColors.matches||!control.animate)return;
  const trace=edge(control,'error');
  if(!trace)return;
  if(reduced.matches){
    play(trace,()=>[{amount:50,opacity:1},{amount:50,opacity:1,offset:.999},{amount:100,opacity:0}],1250);
  }else{
    play(trace,from=>[from,{amount:50,opacity:1,offset:.23},{amount:50,opacity:1,offset:.76},{amount:100,opacity:0}],1520);
  }
}

export function clearGlassError(control){
  const trace=traces.get(control)?.get('error');
  if(trace)play(trace,from=>[from,{amount:100,opacity:0}],reduced.matches?0:220);
}

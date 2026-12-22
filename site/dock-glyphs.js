const size=96;
const edge=[[4,0],[-4,0],[0,4],[0,-4],[3,3],[-3,3],[3,-3],[-3,-3]];

function makeMask(){
  const mask=document.createElement('canvas');
  mask.width=mask.height=size;
  return mask;
}
function pathFor(node){
  if(node.localName!=='rect')return new Path2D(node.getAttribute('d'));
  const path=new Path2D();
  path.roundRect(...['x','y','width','height','rx'].map(k=>Number(node.getAttribute(k))));
  return path;
}
export function dockArtwork(links){
  return links.map(link=>{
    const svg=link.querySelector('svg');
    const [shell,...details]=svg.children;
    const solid=makeMask();
    const context=solid.getContext('2d',{willReadFrequently:true});
    context.scale(size/24,size/24);
    context.fillStyle=context.strokeStyle='#fff';
    context.lineCap=svg.getAttribute('stroke-linecap')||'butt';
    context.lineWidth=Number(svg.getAttribute('stroke-width')||1);
    const outer=pathFor(shell);
    context.fill(outer);
    context.globalCompositeOperation='destination-out';
    for(const node of details){
      context.lineJoin=node.getAttribute('stroke-linejoin')||'miter';
      context.stroke(pathFor(node));
    }
    context.globalCompositeOperation='source-over';
    context.lineJoin=shell.getAttribute('stroke-linejoin')||'miter';
    context.stroke(outer);
    const hollow=makeMask();
    const out=hollow.getContext('2d',{willReadFrequently:true});
    out.scale(size/24,size/24);
    out.fillStyle=out.strokeStyle='#fff';
    out.lineJoin=shell.getAttribute('stroke-linejoin')||'miter';
    out.lineWidth=context.lineWidth;
    if(details.length){
      out.fill(outer);
      out.stroke(outer);
    }
    const source=(details.length?out:context).getImageData(0,0,size,size).data;
    const image=out.createImageData(size,size);
    const alpha=(x,y)=>x>=0&&x<size&&y>=0&&y<size?source[4*(y*size+x)+3]:0;
    for(let y=0;y<size;y++)for(let x=0;x<size;x++){
      const a=alpha(x,y);
      if(!a)continue;
      let inside=a;
      for(const [dx,dy] of edge)inside=Math.min(inside,alpha(x+dx,y+dy));
      const i=4*(y*size+x);
      image.data[i]=image.data[i+1]=image.data[i+2]=255;
      image.data[i+3]=a-inside;
    }
    out.putImageData(image,0,0);
    out.lineWidth=1.2;
    out.lineCap=context.lineCap;
    for(const node of details){
      out.lineJoin=node.getAttribute('stroke-linejoin')||'miter';
      out.stroke(pathFor(node));
    }
    return {hollow,solid};
  });
}

export function createDockInk(dock,links,lens,artwork){
  const overlay=document.createElement('div');
  overlay.className='dock-glyph-ink';
  overlay.setAttribute('aria-hidden','true');
  const icons=links.map((link,index)=>{
    const {solid,hollow}=artwork[index];
    link.style.setProperty('--dock-hollow',`url("${hollow.toDataURL()}")`);
    const icon=document.createElement('i');
    icon.style.maskImage=`url("${solid.toDataURL()}")`;
    overlay.append(icon);
    return icon;
  });
  dock.append(overlay);
  dock.setAttribute('data-dock-artwork','');
  let metric;
  function measure(){
    icons.forEach((icon,index)=>{
      const link=links[index];
      icon.style.left=`${link.offsetLeft+link.offsetWidth/2}px`;
      icon.style.top=`${link.offsetTop+link.offsetHeight/2}px`;
    });
    metric=lens.offsetWidth&&[lens.offsetLeft,lens.offsetTop,lens.offsetWidth,lens.offsetHeight,
      dock.clientWidth,dock.clientHeight];
  }
  return {
    measure,
    paint(position,scaleX,scaleY,presence){
      overlay.hidden=lens.hidden;
      overlay.style.opacity=presence;
      if(overlay.hidden)return;
      if(!metric)measure();
      if(!metric)return;
      const [x,y,width,height,outerWidth,outerHeight]=metric;
      const w=width*scaleX,h=height*scaleY;
      const left=x+(width-w)/2,top=y+position+(height-h)/2;
      const right=outerWidth-left-w,bottom=outerHeight-top-h;
      overlay.style.clipPath=`inset(${top}px ${right}px ${bottom}px ${left}px round ${Math.min(w,h)/2}px)`;
    },
  };
}

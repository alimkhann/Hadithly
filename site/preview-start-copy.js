export const startLabels = {
  "en": "Get started",
  "ar": "ابدأ",
  "ru": "Начать",
  "kk": "Бастау",
  "uz": "Boshlash",
  "tr": "Başlayın",
  "id": "Mulai",
  "ur": "شروع کریں",
  "ky": "Баштоо",
  "fr": "Commencer",
  "es-419": "Comenzar",
  "pt-BR": "Começar",
  "sw": "Anza",
  "hi": "शुरू करें",
  "bn": "শুরু করুন",
  "de": "Loslegen",
  "es": "Comenzar",
  "it": "Inizia",
  "ja": "はじめる",
  "ko": "시작하기",
  "ms": "Mula",
  "nl": "Aan de slag",
  "uk": "Почати",
  "yue-Hant": "開始",
  "zh-Hans": "开始"
};

const hints={
  ar:'اضغط «{start}» لتجربة Hadithly',
  bn:'Hadithly দেখতে «{start}» চাপুন',
  de:'„{start}“ wählen, um Hadithly auszuprobieren',
  es:'Pulsa «{start}» para explorar Hadithly',
  fr:'Appuyez sur « {start} » pour découvrir Hadithly',
  hi:'Hadithly देखने के लिए «{start}» दबाएँ',
  id:'Tekan “{start}” untuk melihat Hadithly',
  it:'Seleziona «{start}» per provare Hadithly',
  ja:'「{start}」を押してHadithlyを体験',
  ko:'‘{start}’를 눌러 Hadithly를 둘러보세요',
  ms:'Tekan “{start}” untuk melihat Hadithly',
  nl:'Kies ‘{start}’ om Hadithly te bekijken',
  kk:'Hadithly-ді көру үшін «{start}» түймесін басыңыз',
  ky:'Hadithly’ни көрүү үчүн «{start}» баскычын басыңыз',
  'pt-BR':'Selecione “{start}” para explorar o Hadithly',
  ru:'Нажмите «{start}», чтобы посмотреть Hadithly',
  sw:'Bonyeza “{start}” kuona Hadithly',
  tr:'Hadithly’yi keşfetmek için “{start}”a basın',
  uk:'Натисніть «{start}», щоб переглянути Hadithly',
  ur:'Hadithly دیکھنے کے لیے «{start}» دبائیں',
  uz:'Hadithly’ni ko‘rish uchun «{start}»ni bosing',
  'yue-Hant':'撳「{start}」試用 Hadithly',
  'zh-Hans':'按下「{start}」体验 Hadithly'
};

export function startCopy(locale,touch) {
  const start=startLabels[locale]||startLabels.en;
  const hint=(hints[locale==='es-419'?'es':locale]||
    (touch?'Tap {start} to preview Hadithly':'Click {start} to preview Hadithly')).replace('{start}',start);
  return {start,hint};
}

export function paintStartLabel(ctx,source,rect,locale) {
  if(locale==='en'||!startLabels[locale])return;
  const {width,height}=ctx.canvas;
  const sourceWidth=source.videoWidth||source.naturalWidth||source.width;
  const sourceHeight=source.videoHeight||source.naturalHeight||source.height;
  if(!sourceWidth||!sourceHeight)return;
  const [left,top,w,h]=rect;
  const [x,y,wide,high]=[left*width,top*height,w*width,h*height];
  ctx.save();
  ctx.globalCompositeOperation='source-over';
  ctx.drawImage(source,(left+.19*w)*sourceWidth,(top+.23*h)*sourceHeight,Math.max(2,.018*w*sourceWidth),.54*h*sourceHeight,
    x+wide*.26,y+high*.23,wide*.48,high*.54);
  ctx.fillStyle='#111';
  ctx.font='600 '+(high*.33)+'px system-ui, sans-serif';
  ctx.textAlign='center';
  ctx.textBaseline='middle';
  ctx.direction=locale==='ar'||locale==='ur'?'rtl':'ltr';
  ctx.fillText(startLabels[locale],x+wide*.5,y+high*.51,wide*.78);
  ctx.restore();
}


const localizedPosters=new WeakSet();

export async function localizeWelcomePoster(stage,handset) {
  if(localizedPosters.has(stage))return;
  const image=stage.querySelector('.phone-fallback img');
  if(!image)return;
  localizedPosters.add(stage);
  try {
    const [response]=await Promise.all([
      fetch('/assets/app-preview/'+handset+'-manifest.json',{signal:AbortSignal.timeout(3000)}),
      image.decode()
    ]);
    if(!response.ok)return;
    const manifest=await response.json();
    const rect=manifest.states?.[manifest.initial]?.actions?.find(action=>action.to==='home')?.rect;
    if(!Array.isArray(rect)||rect.length!==4||!rect.every(Number.isFinite))return;
    const bitmap=await createImageBitmap(image);
    const canvas=document.createElement('canvas');
    canvas.width=bitmap.width;
    canvas.height=bitmap.height;
    const ctx=canvas.getContext('2d');
    if(!ctx){bitmap.close();return;}
    const original=image.src;
    const refresh=()=>{
      const locale=document.documentElement.lang;
      if(locale==='en'||!startLabels[locale]){
        if(image.src!==original)image.src=original;
        return;
      }
      ctx.drawImage(bitmap,0,0);
      paintStartLabel(ctx,bitmap,rect,locale);
      image.src=canvas.toDataURL('image/webp',.95);
    };
    refresh();
    window.addEventListener('hadithly:language',refresh);
  } catch {}
}

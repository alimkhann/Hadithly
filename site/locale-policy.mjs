export const locales = new Set([
  'en','ar','bn','de','es','es-419','fr','hi','id','ja','kk','ko','ky','ms','it','nl','pt-BR','ru','sw','tr','uk','ur','uz','yue-Hant','zh-Hans'
]);

const groups = {
  ar:'AE BH DZ EG IQ JO KW LB LY MA MR OM PS QA SA SD SO SY TN YE',
  bn:'BD',
  de:'AT DE LI',
  es:'ES',
  'es-419':'AR BO CL CO CR CU DO EC GT HN MX NI PA PE PR PY SV UY VE',
  fr:'BJ BF CD CF CG CI FR GA GN MC ML NE SN TG',
  hi:'IN',
  id:'ID',
  it:'IT SM',
  ja:'JP',
  kk:'KZ',
  ko:'KR',
  ms:'BN MY',
  nl:'NL',
  'pt-BR':'BR',
  ru:'KG RU TJ TM UZ',
  uk:'UA',
  sw:'KE TZ',
  tr:'TR',
  ur:'PK',
  'yue-Hant':'HK MO',
  'zh-Hans':'CN'
};
const countryFirst = new Set(['KZ','KG','UZ','TJ','TM']);

export const prefersCountryLanguage=country=>countryFirst.has(country);

const countries = new Map(Object.entries(groups).flatMap(([lang,codes])=>codes.split(' ').map(code=>[code,lang])));
const regions = {
  BE:['nl','fr','de','en'], CA:['en','fr'], CH:['de','fr','en'], IN:['hi','bn','ur','en'],
  KE:['sw','en'], LU:['fr','de','en'], MY:['ms','en','zh-Hans'],
  PK:['ur','en'], SG:['en','ms','zh-Hans'], TZ:['sw','en'],
  US:['en','es-419']
};

const suggestionGroups = [
  ['AM AZ BY GE RU TJ TM', 'ru en'],
  ['KG', 'ky ru en'],
  ['KZ', 'kk ru en'],
  ['MD', 'ru uk en'],
  ['UA', 'uk ru en'],
  ['UZ', 'uz ru en'],
  ['HK', 'yue-Hant en zh-Hans'],
  ['MO', 'yue-Hant zh-Hans en'],
  ['CN', 'zh-Hans en yue-Hant'],
  ['MY SG BN', 'ms en zh-Hans'],
  ['IN', 'hi en bn ur'],
  ['BD', 'bn en'],
  ['PK', 'ur en hi'],
  ['ID', 'id en ms'],
  ['DZ MA TN', 'ar fr en'],
  ['AE BH KW OM QA SA', 'ar en ur'],
  ['LB', 'ar fr en'],
  ['BE', 'nl fr de en'],
  ['CH', 'de fr it en'],
  ['LU', 'fr de en'],
  ['CA', 'en fr'],
  ['US', 'en es-419'],
  ['MC', 'fr it en'],
  ['BR', 'pt-BR es-419 en'],
  ['ES', 'es en fr'],
  ['KE TZ', 'sw en']
];
const regionalSuggestions=new Map(suggestionGroups.flatMap(([codes,tags])=>
  codes.split(' ').map(code=>[code,tags.split(' ')])));

function uniqueLocales(tags) {
  return [...new Set(tags.filter(tag=>locales.has(tag)))];
}

export function languageSuggestions(country,acceptLanguage) {
  if(country==='KZ')return [...regionalSuggestions.get(country)];
  const preferred=browserLocale(headerLanguages(acceptLanguage));
  const regional=languageForCountry(country);
  if(!preferred&&!regional)return [];
  const leading=prefersCountryLanguage(country)?[regional,preferred]:[preferred,regional];
  return uniqueLocales([...leading,...(regionalSuggestions.get(country)||[]),'en']).slice(0,3);
}

export function orderPickerLanguages(labels,suggestions,collation) {
  const pool=Object.keys(labels);
  const pinned=uniqueLocales(suggestions).filter(tag=>Object.hasOwn(labels,tag));
  const leading=new Set(pinned);
  const sorter=new Intl.Collator(collation,{sensitivity:'base'});
  return pinned.concat(pool.filter(tag=>!leading.has(tag))
    .sort((a,b)=>sorter.compare(labels[a],labels[b])||a.localeCompare(b,'en')));
}

function supportedLocale(tag) {
  const normalized=tag.toLowerCase();
  if (/^yue(?:-|$)/.test(normalized)||/^zh-(?:hant-)?(?:hk|mo)(?:-|$)/.test(normalized)) return 'yue-Hant';
  if (normalized==='es'||normalized==='es-es') return 'es';
  if (normalized.startsWith('es-')) return 'es-419';
  if (/^pt(?:-|$)/.test(normalized)) return 'pt-BR';
  if (/^zh(?:$|-(?:hans|cn|sg)(?:-|$))/.test(normalized)) return 'zh-Hans';
  const base=normalized.split('-')[0];
  return locales.has(base)?base:undefined;
}

export function browserLocale(preferred, allowed=locales) {
  for (const tag of preferred) {
    const lang=supportedLocale(tag);
    if (allowed.has(lang)) return lang;
  }
}

function headerLanguages(header) {
  if(typeof header!=='string')return [];
  return header.slice(0,512).split(',').map((item,order)=>{
    const [tag,q]=item.trim().split(';');
    return {tag,q:q===undefined?1:Number(q.trim().match(/^q=(.+)$/i)?.[1]),order};
  }).filter(row=>row.q>0&&row.q<=1).sort((a,b)=>b.q-a.q||a.order-b.order).map(row=>row.tag);
}

export function languageForCountry(country,acceptLanguage) {
  if (typeof country!=='string'||!/^[A-Z]{2}$/.test(country))return undefined;
  const candidates=regions[country];
  const preferred=candidates&&browserLocale(headerLanguages(acceptLanguage),new Set(candidates));
  return preferred||countries.get(country)||candidates?.[0]||'en';
}

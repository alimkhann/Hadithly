import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {test} from 'node:test';
import siteLanguage from '../site/api/site-language.mjs';
import {browserLocale,languageForCountry,languageSuggestions,locales,orderPickerLanguages} from '../site/locale-policy.mjs';
import {webPacks} from '../site/web-language-packs.js';
import {messages} from '../site/site-translations.js';

test('maps country defaults and leaves the Baltics in English',()=>{
  for(const [country,locale] of Object.entries({
    KZ:'kk',KG:'ru',UZ:'ru',TJ:'ru',TM:'ru',UA:'uk',RU:'ru',BY:'en',MD:'en',
    LT:'en',LV:'en',EE:'en',MX:'es-419',ES:'es',BR:'pt-BR',SA:'ar',TR:'tr',
    PK:'ur',IN:'hi',BD:'bn',ID:'id',CN:'zh-Hans',JP:'ja',DE:'de',KR:'ko',HK:'yue-Hant',MO:'yue-Hant',MY:'ms',NL:'nl',IT:'it'
  }))assert.equal(languageForCountry(country),locale,country);
  assert.equal(languageForCountry(undefined),undefined);
});

test('respects supported browser preferences when countries have multiple defaults',()=>{
  assert.equal(languageForCountry('KZ','ru;q=1'),'kk');
  assert.equal(languageForCountry('KG','ky-KG,ru;q=0.7'),'ru');
  assert.equal(languageForCountry('UZ','uz-Latn-UZ'),'ru');
  assert.equal(languageForCountry('UA','en;q=0.9,uk-UA;q=0.7'),'uk');
  assert.equal(languageForCountry('CA','en;q=0.5,fr-CA;q=0.9'),'fr');
  assert.equal(languageForCountry('IN','hi;q=0.4,bn;q=0,de;q=1'),'hi');
  assert.equal(browserLocale(['zh-TW','zh-Hans-CN','en']),'zh-Hans');
  assert.equal(browserLocale(['zh-Hant-HK','en']),'yue-Hant');
  assert.equal(browserLocale(['yue-HK']),'yue-Hant');
  assert.equal(browserLocale(['pt-PT']),'pt-BR');
  assert.equal(browserLocale(['es-MX']),'es-419');
});

test('regional suggestions put the automatic language first, with up to two relevant alternatives',()=>{
  const expected={
    KZ:['kk','ru','en'], KG:['ru','ky','en'], UZ:['ru','uz','en'], UA:['uk','ru','en'],
    HK:['yue-Hant','en','zh-Hans'], MO:['yue-Hant','zh-Hans','en'],
    CA:['en','fr'], CH:['de','fr','it'], BE:['nl','fr','de'], US:['en','es-419'],
    IN:['hi','en','bn'], MY:['ms','en','zh-Hans'], PK:['ur','en','hi'],
    MA:['ar','fr','en'], AE:['ar','en','ur'], KE:['sw','en'], BR:['pt-BR','es-419','en'], LV:['en']
  };
  for(const [country,list] of Object.entries(expected))assert.deepEqual(languageSuggestions(country),list,country);
  assert.deepEqual(languageSuggestions('KZ','ru, en;q=0.8'),['kk','ru','en']);
  assert.deepEqual(languageSuggestions('KZ','de-DE, en;q=0.8'),['kk','ru','en']);
  assert.deepEqual(languageSuggestions('KZ','zz-ZZ'),expected.KZ);
  assert.deepEqual(languageSuggestions('KZ','en-US'),['kk','ru','en']);
  assert.deepEqual(languageSuggestions('KG','ky-KG, en;q=0.8'),['ru','ky','en']);
  assert.deepEqual(languageSuggestions('UZ','uz-Latn-UZ, en;q=0.8'),['ru','uz','en']);
  assert.deepEqual(languageSuggestions('TJ','en-US'),['ru','en']);
  assert.deepEqual(languageSuggestions('TM','tr-TR'),['ru','tr','en']);
  assert.deepEqual(languageSuggestions('RU','en-US'),['en','ru']);
  assert.deepEqual(languageSuggestions('DE','ru-RU'),['ru','de','en']);
  assert.deepEqual(languageSuggestions('UA','fr-FR'),['fr','uk','ru']);
  assert.deepEqual(languageSuggestions('HK','en-US'),['en','yue-Hant','zh-Hans']);
  assert.deepEqual(languageSuggestions(undefined,'ja-JP'),['ja','en']);
  assert.deepEqual(languageSuggestions('CA','fr-CA, en;q=0.8'),['fr','en']);
  assert.deepEqual(languageSuggestions(undefined),[]);
  for(const a of 'ABCDEFGHIJKLMNOPQRSTUVWXYZ')for(const b of 'ABCDEFGHIJKLMNOPQRSTUVWXYZ'){
    const values=languageSuggestions(a+b);
    assert.equal(values[0],languageForCountry(a+b));
    assert.ok(values.length<=3&&new Set(values).size===values.length&&values.every(tag=>locales.has(tag)));
  }
});

test('the rest of the picker follows alphabetic endonym order without repeats',()=>{
  const labels={fr:'Français', de:'Deutsch',en:'English',ja:'日本語',kk:'Қазақша',ru:'Русский',it:'Italiano'};
  assert.deepEqual(orderPickerLanguages(labels,['kk','ru','en','kk','not-a-locale'],'en'),
    ['kk','ru','en','de','fr','it','ja']);
  assert.deepEqual(orderPickerLanguages(labels,['nl','en'],'en'),['en','de','fr','it','kk','ru','ja']);
});

test('every supported site locale covers the main flow',()=>{
  for(const locale of locales){
    if(locale==='en')continue;
    const code=locale==='es-419'?'es':locale;
    const extra=JSON.parse(readFileSync(new URL('../site/locales/'+code+'.json',import.meta.url),'utf8'));
    const base=(code==='kk'||code==='ru')
      ?Object.fromEntries(Object.entries(messages).map(([k,v])=>[k,v[code==='kk'?1:0]]))
      :webPacks[code];
    const pack={...base,...extra};
    for(const key of ['Join the waitlist','Enter your email','Release notes','Privacy policy','What deletion does not do','{count} readers on the waitlist'])
      assert.ok(pack[key]&&pack[key]!==key,locale+':'+key);
    assert.ok(pack['{count} readers on the waitlist'].includes('{count}'),locale);
  }
});

test('country lookup returns languages, not location or IP, with private caching',()=>{
  const response={setHeader(k,v){this[k]=v;},status(v){this.code=v;return this;},json(v){this.body=v;},end(){}};
  siteLanguage({method:'GET',headers:{'x-vercel-ip-country':'KZ','accept-language':'ru-RU','x-forwarded-for':'192.0.2.1'}},response);
  assert.deepEqual(response.body,{language:'kk',suggestions:['kk','ru','en'],countryFirst:true});
  assert.equal(response['Cache-Control'],'private, no-store');
  siteLanguage({method:'GET',headers:{'x-vercel-ip-country':'KZ','accept-language':'en-US'}},response);
  assert.deepEqual(response.body,{language:'kk',suggestions:['kk','ru','en'],countryFirst:true});
  siteLanguage({method:'GET',headers:{'x-vercel-ip-country':'RU','accept-language':'en-US'}},response);
  assert.deepEqual(response.body,{language:'en',suggestions:['en','ru'],countryFirst:false});
  siteLanguage({method:'GET',headers:{}},response);
  assert.deepEqual(response.body,{language:null,suggestions:[],countryFirst:false});
  siteLanguage({method:'POST',headers:{}},response);
  assert.equal(response.code,405);
});

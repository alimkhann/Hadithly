import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {test} from 'node:test';
import {runInNewContext} from 'node:vm';

const script=readFileSync(new URL('../site/vercel-analytics.js',import.meta.url),'utf8');
const key='hadithly.website-analytics';
const on='Website analytics is on in this browser.';
const off='Website analytics is off in this browser.';
const privacy='Analytics is off because of your browser privacy preference.';

function start({hostname='hadithly.app',stored=new Map(),navigator={},blockedWrite=false}={}){
  const toggle={attributes:{},handlers:[],setAttribute(k,v){this.attributes[k]=v;},addEventListener(k,fn){assert.equal(k,'click');this.handlers.push(fn);}};
  const status={textContent:''};
  const document={
    querySelector(selector){return selector==='#website-analytics-opt-out'?toggle:status;},
    createElement(tag){assert.equal(tag,'script');return {};},
    head:{scripts:[],append(node){this.scripts.push(node);}}
  };
  const window={};
  runInNewContext(script,{
    document,window,navigator,URL,location:{hostname,origin:`https://${hostname}`},
    localStorage:{getItem:k=>stored.get(k),setItem(k,v){if(blockedWrite)throw Error('denied');stored.set(k,v);}}
  });
  const click=()=>{for(const fn of toggle.handlers)fn();};
  const filter=()=>window.vaq?.find(([name])=>name==='beforeSend')?.[1];
  return {document,window,toggle,status,stored,click,filter};
}

test('turning analytics off and on persists through reload and starts a formerly disabled loader once',()=>{
  const stored=new Map();
  const initial=start({stored});
  assert.equal(initial.status.textContent,on);
  assert.equal(initial.document.head.scripts.length,1);
  initial.click();
  assert.equal(initial.status.textContent,off);
  assert.equal(initial.toggle.attributes['aria-pressed'],'true');
  assert.equal(stored.get(key),'off');
  assert.equal(initial.filter()({url:'/'}),null);
  const reopened=start({stored});
  assert.equal(reopened.status.textContent,off);
  assert.equal(reopened.document.head.scripts.length,0);
  reopened.click();
  assert.equal(reopened.status.textContent,on);
  assert.equal(reopened.toggle.attributes['aria-pressed'],'false');
  assert.equal(stored.get(key),'on');
  assert.equal(reopened.document.head.scripts.length,1);
  assert.equal(reopened.document.head.scripts[0].src,'/_vercel/insights/script.js');
  assert.equal(typeof reopened.filter(),'function');
  reopened.click();reopened.click();
  assert.equal(reopened.document.head.scripts.length,1);
  assert.equal(start({stored}).status.textContent,on);
});

test('permitted events strip URL parameters and referrer paths without sending private routes',()=>{
  const view=start();
  const event={url:'https://hadithly.app/waitlist/?query=private#fragment',referrer:'https://example.net/private?q=1'};
  assert.equal(view.filter()(event).url,'https://hadithly.app/waitlist/');
  assert.equal(view.filter()(event).referrer,'https://example.net');
  for(const url of ['/privacy/','/hadith/','https://example.net/waitlist/'])assert.equal(view.filter()({url}),null);
  view.click();
  assert.equal(view.filter()(event),null);
});

test('browser privacy signals and nonproduction hosts cannot load or enable analytics',()=>{
  for(const options of [{navigator:{globalPrivacyControl:true}},{navigator:{doNotTrack:'1'}},{hostname:'localhost'}]){
    const stored=new Map([[key,'off']]);
    const view=start({...options,stored});
    assert.equal(view.status.textContent,options.navigator?privacy:off);
    assert.equal(view.toggle.disabled,true);
    assert.equal(view.document.head.scripts.length,0);
    view.click();
    assert.equal(stored.get(key),'off');
    assert.equal(view.document.head.scripts.length,0);
  }
});

test('storage errors do not report a successful preference change',()=>{
  const view=start({stored:new Map([[key,'off']]),blockedWrite:true});
  view.click();
  assert.equal(view.status.textContent,'This browser did not let us save your preference.');
  assert.equal(view.toggle.attributes['aria-pressed'],'true');
  assert.equal(view.document.head.scripts.length,0);
});

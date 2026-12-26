#!/usr/bin/env python3
"""Synchronize the scoped UI-polish copy while preserving unrelated catalog content."""
import hashlib
import copy
import json
import re
import argparse
import subprocess
import xml.etree.ElementTree as ET
from pathlib import Path
from xml.sax.saxutils import escape
ROOT=Path(__file__).resolve().parents[1]
parser=argparse.ArgumentParser(description=__doc__)
parser.add_argument('--check',action='store_true')
parser.add_argument('--source',default='docs/ui-polish-copy.json')
parser.add_argument('--android-only', action='store_true', help='Reuse existing iOS copy without writing its catalog')
args=parser.parse_args()
check=args.check
source=json.loads((ROOT/args.source).read_text())
keys=source['keys']; locales=source['locales']
asset_name=source.get('android_test_fixture_asset')
if asset_name and (Path(asset_name).name != asset_name or not asset_name.endswith('.json')):
    raise SystemExit('Expected a local Android test fixture JSON filename')
if source.get('reuse_indexed_ios'):
    if not args.android_only:
        raise SystemExit('Indexed iOS reuse must not write the catalog')
    indexed=json.loads(subprocess.check_output(['git','show',':ios/Hadithly/Localizable.xcstrings'],cwd=ROOT,text=True))['strings']
    locales={locale:[indexed[key]['localizations'][locale]['stringUnit']['value'] for key in keys] for locale in locales}
if len(locales) != 15 or not all(len(values) == len(keys) and all(values) for values in locales.values()):
    raise SystemExit('Expected complete copy for all keys in fifteen locales')
targets={key:source.get('android_resources',{}).get(key,[{'name':'native_'+hashlib.sha256(key.encode()).hexdigest()[:12],'file':'native.xml'}]) for key in keys}
for resources in targets.values():
    if not resources:
        raise SystemExit('Each copy key requires an Android resource target')
    for resource in resources:
        if not re.fullmatch(r'[a-z][a-z0-9_]*', resource['name']):
            raise SystemExit("Invalid Android resource name: " + resource['name'])
        if Path(resource['file']).name != resource['file'] or not resource['file'].endswith('.xml'):
            raise SystemExit('Expected a local Android XML resource filename')
ids={key:targets[key][0]['name'] for key in keys}

def output(path,text):
    if check:
        if not path.is_file() or path.read_text() != text:
            raise SystemExit(f'UI-polish copy out of date: {path.relative_to(ROOT)}')
    else:
        path.write_text(text)

def after_la2_prefix(text):
    cursor=re.search(r'"strings"\s*:\s*\{',text).end()
    while True:
        cursor+=len(text[cursor:])-len(text[cursor:].lstrip())
        key,end=decoder.raw_decode(text,cursor)
        if not key.startswith('la2.'): return cursor
        value_start=text.index(':',end)+1
        value_start+=len(text[value_start:])-len(text[value_start:].lstrip())
        _,cursor=decoder.raw_decode(text,value_start)
        cursor+=len(text[cursor:])-len(text[cursor:].lstrip())
        if text[cursor]==',': cursor+=1

catalog=ROOT/'ios/Hadithly/Localizable.xcstrings'
text=catalog.read_text(); decoder=json.JSONDecoder()
for i,key in enumerate(keys if not args.android_only else []):
    quoted=json.dumps(key,ensure_ascii=False)
    match=re.search(r'^    '+re.escape(quoted)+r'\s*:\s*',text,re.M)
    entry,end=decoder.raw_decode(text,match.end()) if match else ({'extractionState':'manual','localizations':{}},0)
    original_entry=copy.deepcopy(entry)
    for locale,values in locales.items():
        existing=entry.setdefault('localizations',{}).get(locale,{}).get('stringUnit',{})
        if locale=='en' and existing.get('value')==values[i]: continue
        if existing.get('value') and existing['value']!=key and existing.get('state')=='translated':
            continue
        entry['localizations'][locale]={'stringUnit':{'state':'translated' if locale=='en' else 'needs_review','value':values[i]}}
    if match and entry==original_entry: continue
    value=json.dumps(entry,ensure_ascii=False,indent=2).replace('\n','\n    ')
    if match: text=text[:match.end()]+value+text[end:]
    else:
        insertion=after_la2_prefix(text)
        text=text[:insertion]+quoted+' : '+value+',\n    '+text[insertion:]
json.loads(text)
if not args.android_only: output(catalog,text)

folders={'en':'values','es-419':'values-b+es+419','pt-BR':'values-pt-rBR','id':'values-in'}
for locale,values in locales.items():
    updates={}
    for i,key in enumerate(keys):
        android_value=re.sub(r'%(\d+\$)?@',lambda m:'%'+(m.group(1) or '')+'s',values[i])
        android_value=re.sub(r'%(\d+\$)?lld',lambda m:'%'+(m.group(1) or '')+'d',android_value)
        raw=escape(android_value).replace("'",r"\'").replace('"',r'\"')
        for resource in targets[key]:
            path=ROOT/'android/app/src/main/res'/folders.get(locale,'values-'+locale)/resource['file']
            text=updates.get(path,path.read_text() if path.exists() else '<resources>\n</resources>\n')
            name=resource['name']
            row=f'    <string name="{name}" formatted="false">{raw}</string>'
            pattern=re.compile(r'^[ \t]*<string\b[^>]*name="'+name+r'"[^>]*>.*?</string>',re.M|re.S)
            existing = pattern.search(text)
            if existing:
                if ET.fromstring(existing.group()).text != ET.fromstring(row).text:
                    text=pattern.sub(lambda _:row,text)
            else: text=text.replace('</resources>',row+'\n</resources>')
            updates[path]=text
    for path,text in updates.items():
        draft_note='    <!-- UI-polish locale entries are generated drafts; native review pending. -->'
        if locale != 'en' and draft_note not in text:
            text=text.replace('</resources>',draft_note+'\n</resources>')
        ET.fromstring(text)
        output(path,text)
helper=ROOT/'android/app/src/main/kotlin/com/hadithly/app/core/preferences/NativeCopy.kt'
text=helper.read_text()
for key,name in ids.items():
    quoted=json.dumps(key,ensure_ascii=False)
    kotlin_quoted=quoted.replace('$',r'\$')
    row=f'    {kotlin_quoted} -> R.string.{name}'
    pattern=re.compile(r'^[ \t]*(?:'+re.escape(quoted)+'|'+re.escape(kotlin_quoted)+r') -> R\.string\.\w+',re.M)
    existing = pattern.search(text)
    if existing:
        raw_row = f'{quoted} -> R.string.{name}'
        if existing.group().strip() == raw_row and not re.search(r'\$(?:\w|\{)', key):
            continue
        text=pattern.sub(lambda _:row,text)
    else:
        text=text.replace('    else -> null',row+'\n    else -> null')
output(helper,text)
if asset_name:
    path=ROOT/'android/app/src/androidTest/assets'/asset_name
    if not check: path.parent.mkdir(parents=True,exist_ok=True)
    fixture={'source':args.source,'native_review':source.get('native_review','pending'),'locales':locales,'labels':source.get('fixture_labels',{})}
    if source.get('state_keys'): fixture.update({'keys':keys,'state_keys':source['state_keys'],'search_count_labels':source.get('search_count_labels',{})})
    output(path,json.dumps(fixture,ensure_ascii=False,indent=2)+'\n')
print(f'UI-polish copy synchronized: {len(keys)} keys x {len(locales)} locales; native review pending.')

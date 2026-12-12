import {test} from 'node:test';
import assert from 'node:assert/strict';
import {readFile, readdir} from 'node:fs/promises';
import path from 'node:path';
import vm from 'node:vm';
const repo=path.resolve('../..');
const assets=path.join(repo,'assets/player/tfn');
const settle=()=>new Promise(resolve=>setImmediate(resolve));
async function foliaHost() {
 const calls={created:[],swaps:[],compiled:[]};
 const runtime={options:{},setTfnInsets(){},setTfnLyricScale(){},setTfnFrameRate(){},setPaused(){},setStaticMode(){},setTfnActive(){},renderOnce(){},startTfnLyricArrival(){},setSongMetadata(){},destroy(){},setTuning(){},setRenderScale(){},async swapSong(song){calls.swaps.push(song);}};
 const create=async options=>{calls.created.push(options);runtime.options=options;return runtime;};
 const compile=(lines,seed)=>{calls.compiled.push({lines,seed});return {instrumental:!lines.length};};
 const source=(await readFile(path.join(assets,'folia/host.js'),'utf8')).replace(/^import[\s\S]*?from '\.\/renderer\.js';\n/m,'').replace(/^import .*track_clock\.js';\n/m,'');
 const context={LumierePixiRuntime:{create},HanabiPixiRuntime:{create},compileLumiereProgram:compile,compileHanabiProgram:compile,DEFAULT_LUMIERE_TUNING:{},DEFAULT_HANABI_TUNING:{},SkinTrackClock:class {track={get:()=>0};update(clock){return clock;}},performance:{now:()=>0},AbortController,console,document:{hidden:false,getElementById:()=>({querySelector:()=>null}),documentElement:{style:{setProperty(){}}},addEventListener(){}},window:{TfnNebbiaHost:{postMessage(){}},addEventListener(){}}};
 vm.runInNewContext(source,context);
 return {calls,receive:packet=>context.window.TfnNebbia.receive(packet)};
}
const content=(lines=[])=>({skin:'hanabi',songKey:'qq:1',trackIdentity:'qq:1',song:{seed:8,title:'a',artist:'b',lines},theme:{backgroundColor:'#10121a'},tuning:{},insets:{top:80,bottom:280},performance:{maxFps:30,pixelRatioCap:1.5},lyricScale:1});
const clock={position:1000,duration:200000,playing:true,active:true,reduceMotion:false};
test('TFN rebuilds late lyrics for the same track without changing the stable seed',async()=>{
 const h=await foliaHost();h.receive({sequence:1,clock,content:content()});await settle();
 const late=content([{fullText:'晚到歌词',startTime:1,endTime:3,words:[]}]);
 h.receive({sequence:2,clock,content:late});await settle();
 assert.equal(h.calls.compiled.length,2);
 assert.equal(h.calls.swaps.length,1);
 assert.equal(h.calls.compiled[0].seed,h.calls.compiled[1].seed);
 assert.equal(h.calls.compiled[1].lines[0].fullText,'晚到歌词');
});
test('TFN supplies the lyric insets before its renderer builds the first frame',async()=>{
 const h=await foliaHost();h.receive({sequence:1,clock,content:content()});await settle();
 assert.equal(h.calls.created[0].lyricInsets.top,80);assert.equal(h.calls.created[0].lyricInsets.bottom,280);
});
test('TFN viewport-only updates reuse the compiled lyric program',async()=>{
 const h=await foliaHost();h.receive({sequence:1,clock,content:content()});await settle();
 const changed=content();changed.insets.bottom=295;
 h.receive({sequence:2,clock,content:changed});await settle();
 assert.equal(h.calls.compiled.length,1);assert.equal(h.calls.swaps.length,0);
});
async function filesUnder(dir) {return (await Promise.all((await readdir(dir,{withFileTypes:true})).map(e=>e.isDirectory()?filesUnder(path.join(dir,e.name)):path.join(dir,e.name)))).flat();}
test('every offline TFN module is both present and declared in Flutter assets',async()=>{
 const yaml=await readFile(path.join(repo,'pubspec.yaml'),'utf8');
 const dirs=[...yaml.matchAll(/^\s*- (assets\/player\/tfn\/[^\n]+\/)\s*$/gm)].map(m=>path.join(repo,m[1].trim()).replace(/\/$/,''));
 const files=await filesUnder(assets),missing=[];
 for(const file of files.filter(f=>f.endsWith('.js'))) {
  const source=await readFile(file,'utf8');
  for(const match of source.matchAll(/(?:\bfrom\s*|\bimport\s*\(\s*|\bimport\s*)['"]([^'"]+)['"]/g)) {
   if(!match[1].startsWith('.'))continue;
   const target=path.resolve(path.dirname(file),match[1]);
   if(!files.includes(target)||!dirs.includes(path.dirname(target)))missing.push(path.relative(assets,target));
  }
 }
 assert.deepEqual(missing,[]);
});

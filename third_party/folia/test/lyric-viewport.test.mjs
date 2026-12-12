import {test} from 'node:test';
import assert from 'node:assert/strict';
import {build} from 'esbuild';
const compiled=await build({entryPoints:['src/components/visualizer/lyricViewport.ts'],bundle:true,write:false,format:'esm',platform:'node'});
const {lyricViewport,lyricRegion}=await import('data:text/javascript;base64,'+Buffer.from(compiled.outputFiles[0].text).toString('base64'));
test('lyric viewport reserves controls while retaining full background dimensions',()=>{
 assert.deepEqual(lyricViewport(800,{top:80,bottom:280}),{top:80,bottom:280,height:440});
 assert.deepEqual(lyricViewport(100,{top:80,bottom:280}),{top:80,bottom:19,height:1});
});
test('mobile lyric regions retain left and right reading margins',()=>{
 const r=lyricRegion({cx:.98,cy:.5,w:1.2,h:.6},800,{top:80,bottom:280});
 assert.ok(r.cx-r.w/2>=.0799);assert.ok(r.cx+r.w/2<=.9201);
 assert.ok((r.cy-r.h/2)*800>=80);assert.ok((r.cy+r.h/2)*800<=520);
});

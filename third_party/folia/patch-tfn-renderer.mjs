// Repeatable DuckMusic mobile adaptations for the locally pinned Folia artifact.
// Baseline origin/revision and source module list: assets/player/tfn/folia/sources.json.
// The baseline is the checked-in, readable ES module, not the minified classic build.
import {readFile,writeFile} from 'node:fs/promises';
const target=new URL('../../assets/player/tfn/folia/renderer.js',import.meta.url);
let source=await readFile(target,'utf8');
function replaceOnce(before,after) {
 if(source.includes(after))return;
 if(!source.includes(before))throw new Error('Pinned TFN patch no longer matches: '+before.slice(0,100));
 source=source.replace(before,after);
}
// Both runtimes install their first scene before create() resolves. Set the native
// viewport first so paragraph 0 has the same geometry as later cached paragraphs.
const before='    await runtime.install();';
const after='    // DuckMusic: native control insets must precede the first scene build.\n    runtime.setTfnInsets(options.lyricInsets?.top ?? 0, options.lyricInsets?.bottom ?? 0, false);\n    await runtime.install();';
if(!source.includes(after)) {
 const count=source.split(before).length-1;
 if(count!==2)throw new Error('Expected the two pinned Pixi runtime install sites; got '+count);
 source=source.replaceAll(before,after);
}
// Keep portrait text blocks inside the reading margins even for off-center shots.
replaceOnce('region: { ...profile.region, cy: (top + profile.region.cy * safeHeight) / height, h: profile.region.h * safeHeight / height }',
  `region: { ...profile.region,
      w: Math.min(.84, profile.region.w),
      cx: Math.max(.08 + Math.min(.84, profile.region.w) / 2, Math.min(.92 - Math.min(.84, profile.region.w) / 2, profile.region.cx)),
      cy: (top + profile.region.cy * safeHeight) / height, h: profile.region.h * safeHeight / height }`);
await writeFile(target,source);

// Exercise real appearance bootstrap against OS changes, persisted choices and denied storage.
const fs = require('node:fs'), vm = require('node:vm'), assert = require('node:assert/strict');
const source = fs.readFileSync(require('node:path').join(__dirname, '../prototype/appearance.js'), 'utf8');
function boot(saved, dark = false, denied = false) {
 const storage = new Map(saved == null ? [] : [['kacha.appearance', saved]]), listeners = {};
 const media = { matches: dark, addEventListener: (_, fn) => listeners.media = fn };
 const document = { documentElement: {dataset:{}, style:{}}, querySelector: () => ({setAttribute:(_, value) => document.meta=value}) };
 const context = { document, window:{matchMedia:()=>media, addEventListener:(_,fn)=>listeners.storage=fn}, localStorage:{getItem:k=>storage.get(k),setItem:(k,v)=>{if(denied)throw Error('denied');storage.set(k,v);}} };
 vm.runInNewContext(source,context);
 return {api:context.window.KachaAppearance,document,storage,system(value){media.matches=value;listeners.media();},external(value){storage.set('kacha.appearance',value);listeners.storage({key:'kacha.appearance'});}};
}
let checks=0;function test(name, fn){fn();checks++;console.log('PASS '+name);}
test('new install follows light and dark system changes',()=>{const b=boot();assert.equal(b.api.choice,'system');assert.equal(b.document.documentElement.dataset.theme,'light');b.system(true);assert.equal(b.document.documentElement.dataset.theme,'dark');b.system(false);assert.equal(b.document.meta,'#ffffff');});
test('explicit preference ignores OS changes and restores after restart',()=>{const b=boot();assert.ok(b.api.set('dark'));b.system(false);assert.equal(b.document.documentElement.style.colorScheme,'dark');const restored=boot(b.storage.get('kacha.appearance'));assert.equal(restored.document.documentElement.dataset.theme,'dark');});
test('system resumes current OS preference immediately',()=>{const b=boot('dark');b.api.set('system');assert.equal(b.document.documentElement.dataset.theme,'light');b.system(true);assert.equal(b.document.documentElement.dataset.theme,'dark');});
test('corrupt preference falls back to system',()=>{const b=boot('garbage',true);assert.equal(b.api.choice,'system');assert.equal(b.document.documentElement.dataset.theme,'dark');});
test('failed write leaves effective preference unchanged',()=>{const b=boot('system',false,true);assert.equal(b.api.set('dark'),false);assert.equal(b.api.choice,'system');assert.equal(b.document.documentElement.dataset.theme,'light');});
test('changes in another tab are applied',()=>{const b=boot('light',true);b.external('system');assert.equal(b.document.documentElement.dataset.theme,'dark');b.external('light');assert.equal(b.document.documentElement.dataset.theme,'light');});
// Explicit palette contrast checks for text on the actual neutral surfaces and filled actions.
const css=fs.readFileSync(require('node:path').join(__dirname,'../prototype/styles.css'),'utf8');
const palette=selector=>Object.fromEntries([...css.match(selector)[1].matchAll(/--([\w-]+):(#\w+)/g)].map(m=>[m[1],m[2]]));
const luminance=hex=>{const rgb=hex.slice(1).match(/../g).map(x=>parseInt(x,16)/255).map(x=>x<=.04045?x/12.92:((x+.055)/1.055)**2.4);return .2126*rgb[0]+.7152*rgb[1]+.0722*rgb[2];};
const ratio=(a,b)=>{const x=luminance(a),y=luminance(b);return (Math.max(x,y)+.05)/(Math.min(x,y)+.05);};
for(const [name,selector] of [['light',/:root\{([^}]+)\}/],['dark',/:root\[data-theme=dark\]\{([^}]+)\}/]]){
 const colors=palette(selector);
 test(name+' primary, secondary, destructive text >= 4.5:1',()=>{for(const fg of ['text','muted','red'])for(const bg of ['bg','surface','selected'])assert.ok(ratio(colors[fg],colors[bg])>=4.5,fg+' on '+bg);assert.ok(ratio('#ffffff',colors['danger-fill'])>=4.5);assert.ok(ratio(colors['text'],colors['inverse'])>=4.5);});
}
console.log(checks+' appearance checks passed');

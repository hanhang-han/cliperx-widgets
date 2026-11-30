import test from 'node:test';
import assert from 'node:assert/strict';
import {validateManifest,validateResult,validateSurface,validateImageRequest,validResourceReference} from '../lib/contract.mjs';
const manifest=validateManifest({id:'com.example.images',name:'照片',version:'1.0.0',apiVersion:9,author:'Example',description:'Photo resources',license:'MIT',symbol:'photo',sizes:['wide'],refreshSeconds:60,permissions:{imageImport:true},presentation:{card:'standard',workspace:'app',workspaceHeight:476}});
const ref='media:5A35C83D-4D4B-450D-8412-0D440156628B';
test('API 14 image sequences reject unsupported APIs, external media, invalid grids and excessive frame rates',()=>{
  const image={id:'scene',kind:'image',image:'asset:scene',pixelated:true,imageSequence:{columns:4,rows:14,frames:[0,1,2,3],frameMilliseconds:180,loop:true}};
  validateSurface(image,14);
  assert.throws(()=>validateSurface(image,13),/API 14/);
  assert.throws(()=>validateSurface({...image,image:ref},14));
  assert.throws(()=>validateSurface({...image,kind:'text'},14));
  for(const patch of [{columns:0},{columns:17},{rows:1.5},{rows:17},{frames:[]},{frames:Array(13).fill(0)},
    {frames:[56]},{frames:[-1]},{frames:[NaN]},{frameMilliseconds:99},{frameMilliseconds:2001},{frameMilliseconds:100.5},{loop:'true'}]){
    assert.throws(()=>validateSurface({...image,imageSequence:{...image.imageSequence,...patch}},14));
  }
  validateSurface({...image,imageSequence:{columns:1,rows:1,frames:[0],frameMilliseconds:2000,loop:false}},14);
  assert.throws(()=>validateSurface({id:'p',kind:'image',image:'asset:scene',pixelated:'yes'},14));
});
test('image imports require an API 9 permission and explicit user action',()=>{
  const result={view:{title:'照片',value:'打开'},state:{},effects:[{type:'image.open',value:JSON.stringify({event:'attachPhoto',context:'draft_new'})}]};
  validateResult(result,manifest,'choose');
  assert.throws(()=>validateResult(result,manifest,null));
  assert.throws(()=>validateResult(result,{...manifest,permissions:{imageImport:false}},'choose'));
  assert.throws(()=>validateManifest({...manifest,apiVersion:8}));
  assert.throws(()=>validateImageRequest(JSON.stringify({event:'../escape'})));
  assert.throws(()=>validateImageRequest(JSON.stringify({event:'attach',context:'x'.repeat(121)})));
});
test('image nodes and cards accept only packaged or instance-scoped resource references',()=>{
  for(const image of [ref,'asset:coast']){
    const surface={id:'photo',kind:'image',image,imageFit:'contain',height:226};
    validateResult({view:{title:'照片',value:'打开',image,surface},state:{},effects:[]},manifest);
    assert.throws(()=>validateSurface(surface,8));
  }
  for(const value of ['file:///etc/passwd','https://example.com/x.jpg','media:../escape','asset:../escape','media:bad'])assert.equal(validResourceReference(value),false);
  assert.throws(()=>validateSurface({id:'p',kind:'image',image:ref,imageFit:'stretch'},9));
  assert.throws(()=>validateResult({view:{title:'x',value:'x',image:ref},state:{},effects:[]},{...manifest,permissions:{imageImport:false}}));
  validateResult({view:{title:'x',value:'x',image:'asset:coast'},state:{},effects:[]},{...manifest,permissions:{imageImport:false}});
});
test('new layout hints are bounded and do not silently change old API surfaces',()=>{
  const tree={id:'root',kind:'row',rowAlignment:'top',children:[{id:'list',kind:'list',event:'select',label:'记录',metaPlacement:'trailing',items:[]}]};
  validateSurface(tree,9);assert.throws(()=>validateSurface(tree,8));
  assert.throws(()=>validateSurface({...tree,rowAlignment:'absolute'},9));
  assert.throws(()=>validateManifest({...manifest,presentation:{...manifest.presentation,workspaceHeight:900}}));
});

import test from 'node:test';
import assert from 'node:assert/strict';
import { validateSurface, validateFileRequest, validateManifest, validateResult } from '../lib/contract.mjs';
import { preview, defaultContext } from '../lib/protocol.mjs';

test('API 8 count capability and package popovers require explicit compatible manifests',()=>{
  const value={id:'com.example.counter',name:'统计',version:'1.0.0',apiVersion:8,author:'Example',description:'Aggregate count capability',license:'MIT',symbol:'keyboard',sizes:['wide'],refreshSeconds:3600,
    presentation:{card:'standard',workspace:'app',popover:true,popoverWidth:1120,popoverHeight:665},permissions:{keyboardUsage:true},subscriptions:['keyboard']};
  const allowed=validateManifest(value);
  assert.throws(()=>validateManifest({...value,apiVersion:7}));
  assert.throws(()=>validateManifest({...value,presentation:{...value.presentation,popoverWidth:Infinity}}));
  const result={view:{title:'统计',value:'0'},state:{},effects:[{type:'keyboard.setPaused',value:'true'}]};
  validateResult(result,allowed,'pause');
  assert.throws(()=>validateResult(result,allowed,null));
  assert.throws(()=>validateResult(result,{...allowed,permissions:{...allowed.permissions,keyboardUsage:false}},'pause'));
});

test('native data maps reject unknown APIs, duplicate cells and unbounded geometry',()=>{
  const map={id:'map',kind:'heatmap',label:'分布',event:'select',canvasWidth:10,canvasHeight:4,
    cells:[{id:'first',label:'A',x:0,y:0,width:1,height:1,value:3}]};
  validateSurface(map,8);
  assert.throws(()=>validateSurface(map,7));
  for(const cells of [[map.cells[0],map.cells[0]],[{...map.cells[0],width:11}],[{...map.cells[0],value:NaN}],[{...map.cells[0],x:-1}]])
    assert.throws(()=>validateSurface({...map,cells},8));
});

const manifest=validateManifest({id:'com.example.surface',name:'交互工具',version:'1.0.0',apiVersion:7,author:'Example',description:'Generic interactive surface',license:'MIT',symbol:'square',sizes:['wide'],refreshSeconds:3600,
  presentation:{card:'standard',workspace:'app'},permissions:{fileRead:true,fileWrite:true}});
test('API 7 validates package-owned fields and permits realistic persistent text',()=>{
  const surface={id:'root',kind:'column',children:[{id:'body',kind:'editor',event:'edit',label:'正文',value:'文'.repeat(2000),maxLength:10000}]};
  validateResult({view:{title:'工具',value:'打开',surface},state:{text:'文'.repeat(10000)},effects:[]},manifest);
  assert.throws(()=>validateResult({view:{title:'工具',value:'打开',surface},state:{},effects:[]},{...manifest,apiVersion:6}));
});
test('invalid trees, repeated identities, unknown controls and bad rows fail before rendering',()=>{
  for(const tree of [
    {id:'root',kind:'column',children:[{id:'root',kind:'text',text:'x'}]},
    {id:'root',kind:'webview'}, {id:'root',kind:'split',children:[]},
    {id:'root',kind:'editor',label:'正文',event:'edit',value:'long',maxLength:2},
    {id:'root',kind:'list',label:'列表',event:'select',items:[{id:'same',title:'a'},{id:'same',title:'b'}]},
    {id:'root',kind:'text',text:'x',width:Infinity}
  ])assert.throws(()=>validateSurface(tree));
});
test('file operations require API 7 permissions, explicit action and user-chosen paths',()=>{
  const save={type:'file.save',value:JSON.stringify({name:'backup.json',content:'{"notes":[]}'})};
  validateResult({view:{title:'工具',value:'打开'},state:{},effects:[save]},manifest,'export');
  assert.throws(()=>validateFileRequest(JSON.stringify({name:'../escape.json',content:'x'}),true));
  assert.throws(()=>validateResult({view:{title:'工具',value:'打开'},state:{},effects:[save]},manifest));
  assert.throws(()=>validateFileRequest(JSON.stringify({types:['app'],event:'import'}),false));
  assert.throws(()=>validateResult({view:{title:'工具',value:'打开'},state:{},effects:[save]},{...manifest,permissions:{}},'export'));
});
test('input and recovered file events cannot trigger native side effects',()=>{
  const pkg={manifest,script:`defineWidget({render(){return {title:'工具',value:'打开'}},onEvent(){return {effects:[{type:'file.save',value:JSON.stringify({name:'x.txt',content:'x'})}]}}});`};
  assert.throws(()=>preview(pkg,defaultContext(manifest),null,{id:'edit',value:'x',origin:'input'}),/Effects require/);
  assert.throws(()=>preview(pkg,defaultContext(manifest),null,{id:'import',value:'x',origin:'file'}),/Effects require/);
  assert.equal(preview(pkg,defaultContext(manifest),null,{id:'export',value:'',origin:'action'}).effects.length,1);
});
test('composed surfaces support bounded typography, intrinsic groups, symbols and real action menus',()=>{
  const tree={id:'root',kind:'column',alignment:'center',children:[
    {id:'composition',kind:'column',grow:false,maxWidth:300,children:[
      {id:'symbol',kind:'icon',symbol:'note.text',style:'badge',width:64,height:64,fontSize:28},
      {id:'heading',kind:'text',text:'记录',fontSize:18,weight:'semibold',alignment:'center'}]},
    {id:'more',kind:'menu',label:'管理记录',children:[
      {id:'export',kind:'button',label:'导出',event:'export'},
      {id:'separator',kind:'divider'},
      {id:'remove',kind:'button',label:'永久删除',event:'purge',variant:'destructive',confirmation:'此操作无法撤销。'}]}]};
  validateSurface(tree);
  for(const node of [
    {...tree,alignment:'absolute'}, {...tree,maxWidth:Infinity}, {...tree,maxWidth:0},
    {...tree,fontSize:80}, {...tree,weight:'thin'}, {...tree,grow:'yes'},
    {id:'missing',kind:'icon'}, {id:'empty',kind:'menu',label:'空菜单',children:[]},
    {id:'editor_menu',kind:'menu',label:'菜单',children:[{id:'body',kind:'editor',label:'正文',event:'edit'}]}
  ])assert.throws(()=>validateSurface(node));
});

import {test} from 'vitest';
import assert from 'node:assert/strict';
import {releaseVersion} from './store-release.mjs';

function store(state, build='130') {
  const posts=[];
  const request=async(path,params,method,body)=>{
    if(method==='POST'){ posts.push([path,body.relationships.appStoreVersion.data.id]); state='PROCESSING_FOR_APP_STORE'; return; }
    return {data:[{id:'v',attributes:{appStoreState:state,releaseType:'MANUAL'},
      relationships:{build:{data:{type:'builds',id:'b'}}}}],
      included:[{type:'builds',id:'b',attributes:{version:build}}]};
  };
  return {posts,request};
}
const now=async()=>{};

test('geeft alleen de juiste, goedgekeurde versie vrij', async()=>{
  const ok=store('PENDING_DEVELOPER_RELEASE');
  assert.equal(await releaseVersion('a',ok.request,'2.23.0/130',false,now),'PENDING_DEVELOPER_RELEASE');
  assert.equal(ok.posts.length,0);
  assert.equal(await releaseVersion('a',ok.request,'2.23.0/130',true,now),'PROCESSING_FOR_APP_STORE');
  assert.deepEqual(ok.posts,[['appStoreVersionReleaseRequests','v']]);
});

test('weigert een andere build, een andere stand en een onvolledig doel', async()=>{
  for (const [s,target] of [[store('PENDING_DEVELOPER_RELEASE','126'),'2.23.0/130'],
    [store('WAITING_FOR_REVIEW'),'2.23.0/130'],[store('PENDING_DEVELOPER_RELEASE'),'2.23.0']]) {
    await assert.rejects(releaseVersion('a',s.request,target,true,now));
    assert.equal(s.posts.length,0);
  }
});

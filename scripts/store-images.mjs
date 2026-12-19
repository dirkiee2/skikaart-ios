import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { createHash } from 'node:crypto';
import { setTimeout as sleep } from 'node:timers/promises';

// Alleen vooraf gecontroleerde PNG's uit de opgegeven Actions-artefacten.
export function checkedFiles(set) {
  assert.ok(['APP_IPHONE_67','APP_WATCH_SERIES_10'].includes(set.type));
  const size = set.type === 'APP_IPHONE_67' ? [1320,2868] : [416,496];
  assert.ok(set.files.length > 0 && set.files.length <= 10);
  return set.files.map(({name,sha256}) => {
    assert.match(name, /^[a-z0-9-]+\.png$/i);
    const data = readFileSync('selected-shots/'+set.type+'/'+name);
    assert.equal(createHash('sha256').update(data).digest('hex'),sha256);
    assert.equal(data.subarray(0,8).toString('hex'),'89504e470d0a1a0a');
    assert.deepEqual([data.readUInt32BE(16),data.readUInt32BE(20),data[24],data[25]], [...size,8,2]);
    // App Store Connect gebruikt dit formaat voor sourceFileChecksum.
    return {name,data,checksum:createHash('md5').update(data).digest('hex')};
  });
}

export async function uploadScreens(locID,request) {
  const sources = JSON.parse(readFileSync('docs/app-store/screens.json','utf8'));
  const verified = sources.map(set=>({type:set.type,files:checkedFiles(set)}));
  const get = async (path, params={})=>(await request(path,params)).data;
  const create = async (type,attributes,rel,parent,id) => (await request(type,{},'POST',{
    type, attributes, relationships:{[rel]:{data:{type:parent,id}}}
  })).data;
  const parent='appStoreVersionLocalizations';
  const sets = await get(parent+'/'+locID+'/appScreenshotSets');
  for(const {type,files} of verified){
    const set = sets.find(i=>i.attributes.screenshotDisplayType===type)
      ?? await create('appScreenshotSets',{screenshotDisplayType:type},'appStoreVersionLocalization',parent,locID);
    const list = () => get('appScreenshotSets/'+set.id+'/appScreenshots');
    const before = await list();
    assert.ok(before.every((item,i)=>item.attributes.fileName===files[i]?.name &&
      item.attributes.sourceFileChecksum===files[i]?.checksum),'Bestaande afbeeldingen wijken af. Geen wijziging.');
    for(const file of files.slice(before.length)){
      const shot=await create('appScreenshots',{fileSize:file.data.length,fileName:file.name},
        'appScreenshotSet','appScreenshotSets',set.id);
      for(const op of shot.attributes.uploadOperations){
        assert.ok(op.method==='PUT' && new URL(op.url).protocol==='https:');
        const headers=Object.fromEntries(op.requestHeaders.map(h=>[h.name,h.value]));
        const response=await fetch(op.url,{method:op.method,headers,redirect:'error',signal:AbortSignal.timeout(45000),
          body:file.data.subarray(op.offset,op.offset+op.length)}).catch(()=>{throw new Error('Bestandsoverdracht onderbroken')});
        assert.ok(response.ok,'Bestandsoverdracht HTTP '+response.status);
      }
      await request('appScreenshots/'+shot.id,{},'PATCH',{type:'appScreenshots',id:shot.id,
        attributes:{uploaded:true,sourceFileChecksum:file.checksum}});
      console.log('Concept · ontvangen',type,file.name);
    }
    for(let i=0;i<12;i++){
      const rows=await list();
      const states=rows.map(item=>item.attributes.assetDeliveryState?.state);
      if (rows.length===files.length && states.every(v=>v==='COMPLETE')) {
        assert.ok(rows.every((item,k)=>item.attributes.sourceFileChecksum===files[k].checksum));
        console.log('Concept · gecontroleerd',type,rows.length);
        break;
      }
      console.log('Concept · verwerking',type,states.join(','));
      assert.ok(i<11 && !states.includes('FAILED'),'Controleer de verwerking bij Apple');
      await sleep(3500);
    }
  }
}

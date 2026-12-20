import {test} from 'vitest';
import assert from 'node:assert/strict';
import {prepareMarkets} from './store-markets.mjs';

test('alleen gratis in NLD en BEL, geen dubbele instellingen', async()=>{
  const writes=[];
  const data = {
    'apps/a/appStoreVersions':[{attributes:{appStoreState:'PREPARE_FOR_SUBMISSION'}}],
    'apps/a/appAvailabilityV2':null,'apps/a/appPriceSchedule':null,
    'apps/a/appPricePoints':[{id:'free',attributes:{customerPrice:'0.00'}}],
    'territories':['NLD','AUT','BEL'].map(id=>({id}))
  };
  async function request(path,params,method,body,included) {
    if(method==='POST'){
      writes.push(path);
      if(path==='appPriceSchedules'){
        data['apps/a/appPriceSchedule']={...body,id:'s'};
        data['appPriceSchedules/s/manualPrices']=included;
      } else {
        data['apps/a/appAvailabilityV2']={...body,id:'m'};
        data['/v2/appAvailabilities/m/territoryAvailabilities']=included;
        assert.deepEqual(included.map(row=>row.attributes.available),[true,false,true]);
      }
      return;
    }
    assert.ok(Object.hasOwn(data,path));
    return {data:data[path],included:[{type:'appPricePoints',id:'free',attributes:{customerPrice:'0'}}]};
  }
  data['apps/a/appPricePoints'][0].attributes.customerPrice='1.00';
  await assert.rejects(prepareMarkets('a',request));
  assert.equal(writes.length,0);
  data['apps/a/appPricePoints'][0].attributes.customerPrice='0.00';
  await prepareMarkets('a',request);
  await prepareMarkets('a',request);
  assert.deepEqual(writes,['appPriceSchedules','/v2/appAvailabilities']);
});

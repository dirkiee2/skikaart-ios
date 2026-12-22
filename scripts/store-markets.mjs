import { strict as assert } from 'node:assert';

// Alleen de eerste uitgave. Laat bestaande prijs- en landenkeuzes ongemoeid.
export async function prepareMarkets(id, request) {
  const prefix = 'apps/'+id+'/';
  const link = (type,id)=>({data:{type,id}});
  const app = link('apps',id);
  const optional = async(path, params={})=>{
    try { return (await request(path,params)).data; }
    catch (e) { if (!e.message.includes('HTTP 404')) throw e; return null; }
  };
  const versions = await request(prefix+'appStoreVersions', {limit:200});
  assert.equal(versions.links?.next ?? null,null);
  assert.equal(versions.data.length,1);
  assert.equal(versions.data[0].attributes.appStoreState,'PREPARE_FOR_SUBMISSION');
  const current = await optional(prefix+'appAvailabilityV2');
  const schedule = await optional(prefix+'appPriceSchedule',{include:'manualPrices,baseTerritory'});
  if (!schedule?.relationships?.manualPrices?.data?.length && !schedule?.relationships?.baseTerritory?.data) {
    const points = await request(prefix+'appPricePoints',{'filter[territory]':'NLD',limit:200});
    const free = points.data.find(p=>/^0([.]0+)?$/.test(p.attributes.customerPrice));
    assert.ok(free?.id,'Geen gratis Nederlands prijspunt gevonden');
    const price = {type:'appPrices',id:'${free}'};
    await request('appPriceSchedules',{},'POST',{type:'appPriceSchedules',relationships:{
      app,baseTerritory:link('territories','NLD'),manualPrices:{data:[price]},
    }},[{...price,attributes:{startDate:null},relationships:{appPricePoint:link('appPricePoints',free.id)}}]);
    console.log('Concept · Gratis prijs voorbereid');
  }
  const checked = await request(prefix+'appPriceSchedule',{include:'manualPrices,baseTerritory'});
  assert.equal(checked.data.relationships.baseTerritory.data?.id,'NLD');
  const priceRows = await request('appPriceSchedules/'+encodeURIComponent(checked.data.id)+'/manualPrices',
    {'filter[territory]':'NLD', include:'appPricePoint',limit:200});
  assert.equal(priceRows.data.length,1);
  const point = priceRows.data[0].relationships.appPricePoint.data.id;
  assert.match(priceRows.included.find(p=>p.type==='appPricePoints' && p.id===point).attributes.customerPrice,/^0([.]0+)?$/);
  console.log('Concept · Nederlandse basisprijs gratis gecontroleerd');
  const selected = ['BEL','NLD'];
  if (!current) {
    const all = await request('territories',{limit:200});
    assert.ok(!all.links?.next && selected.every(code=>all.data.some(t=>t.id===code)));
    const refs = all.data.map(({id})=>({type:'territoryAvailabilities',id:'${'+id+'}'}));
    await request('/v2/appAvailabilities',{},'POST',{type:'appAvailabilities',attributes:{availableInNewTerritories:false},
      relationships:{app,territoryAvailabilities:{data:refs}}},refs.map((ref,i)=>({
        ...ref,attributes:{available:selected.includes(all.data[i].id)},
        relationships:{territory:link('territories',all.data[i].id)}
      })));
  }
  const markets = await request(prefix+'appAvailabilityV2',{});
  assert.equal(markets.data.attributes.availableInNewTerritories,false);
  const countries = await request('/v2/appAvailabilities/'+encodeURIComponent(markets.data.id)+'/territoryAvailabilities',
    {include:'territory',limit:200});
  assert.ok(!countries.links?.next);
  assert.deepEqual(countries.data.filter(t=>t.attributes.available).map(t=>t.relationships.territory.data.id).sort(),selected);
  console.log('Concept · Alleen Nederland en België gecontroleerd');
}

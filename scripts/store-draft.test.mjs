import { test } from 'vitest';
import assert from 'node:assert/strict';
import {prepareDraft,fields} from './store-draft.mjs';

function mock(state) {
  const version = {type:'appStoreVersions', id:'1', attributes:{appStoreState:state,versionString:'1.0'}};
  const info = {type:'appInfos',id:'2',attributes:{appStoreState:state},relationships:{primaryCategory:{data:null},secondaryCategory:{data:null}}};
  const locale = {type:'appStoreVersionLocalizations',id:'3',attributes:{locale:'nl-NL',description:'Eigen tekst'}};
  const app = {type:'appInfoLocalizations',id:'4',attributes:{locale:'nl-NL'}};
  const db = {'apps/test/appStoreVersions':[version],'apps/test/appInfos':[info],
    'appInfos/2/appInfoLocalizations':[app],'appStoreVersions/1/appStoreVersionLocalizations':[locale],
    'appStoreVersions/1/appStoreReviewDetail':null};
  for (const row of [version,info,locale,app]) db[row.type+'/'+row.id]=row;
  const age=db['appInfos/2/ageRatingDeclaration']=db['ageRatingDeclarations/6']={type:'ageRatingDeclarations',id:'6',attributes:{}};
  const writes=[];
  const request = async (path,params,method='GET',body) => {
    if(method==='POST' && path==='appStoreReviewDetails'){
      writes.push(path);
      db['appStoreVersions/1/appStoreReviewDetail']=db[path+'/5']={...body,id:'5'};
    } else {
      assert.ok(Object.hasOwn(db,path));
      if(method==='PATCH') {
        writes.push(path);
        Object.assign(db[path].attributes,body.attributes);
        if(body.relationships) Object.assign(db[path].relationships,body.relationships);
      } else assert.equal(method,'GET');
    }
    return {data:db[path]};
  };
  return {request,version,locale,writes,age};
}

test('geen wijzigingen bij een ingediende versie', async () => {
  const {request,writes}=mock('IN_REVIEW');
  await assert.rejects(prepareDraft('test',request,'text'));
  assert.equal(writes.length,0);
});
test('bestaande tekst behouden, geen verzending, geen dubbele notities', async () => {
  const {request,writes,version,locale}=mock('PREPARE_FOR_SUBMISSION');
  await prepareDraft('test',request,'text');
  await prepareDraft('test',request,'text');
  assert.equal(locale.attributes.description,'Eigen tekst');
  assert.equal(version.attributes.versionString,fields().version);
  assert.equal(version.attributes.releaseType,'MANUAL');
  assert.equal(writes.filter(p=>p==='appStoreReviewDetails').length,1);
});

test('geen afbeeldingen toevoegen bij een andere versie of na indiening',async()=>{
  for (const state of ['PREPARE_FOR_SUBMISSION','WAITING_FOR_REVIEW']) {
    const {request,version,writes}=mock(state);
    if (state==='WAITING_FOR_REVIEW') version.attributes.versionString=fields().version;
    await assert.rejects(prepareDraft('test',request,'images'));
    assert.equal(writes.length,0);
  }
});

test('bijwerken van het winterconcept behoudt handmatig bewerkte tekst', async () => {
  for (const earlier of ['2.22.0','2.22.1','2.22.2']) {
    const {request,version,locale}=mock('PREPARE_FOR_SUBMISSION');
    version.attributes.versionString=earlier;
    await prepareDraft('test',request,'text');
    assert.equal(version.attributes.versionString,fields().version);
    assert.equal(locale.attributes.description,'Eigen tekst');
  }
});

test('leeftijd alleen in leeg concept, geen override, geen overschrijving',async()=>{
  for (const conflict of [true,false]) {
    const {request,age,writes}=mock('PREPARE_FOR_SUBMISSION');
    if(conflict) age.attributes.sharedLocation=false;
    await prepareDraft('test',request,'text');
    await prepareDraft('test',request,'text');
    assert.equal(writes.filter(p=>p===age.type+'/6').length,conflict?0:1);
    assert.equal(age.attributes.sharedLocation,!conflict);
    assert.equal(age.attributes.messagingAndChat,conflict?undefined:true);
    assert.equal(age.attributes.ageRatingOverrideV2,undefined);
    assert.equal(age.attributes.kidsAgeBand,undefined);
  }
});

test('geen marktinstellingen bij een andere versie of automatische uitgave',async()=>{
  const {request,version,writes}=mock('PREPARE_FOR_SUBMISSION');
  await assert.rejects(prepareDraft('test',request,'markets'));
  version.attributes.versionString=fields().version;
  await assert.rejects(prepareDraft('test',request,'markets'));
  assert.equal(writes.length,0);
});

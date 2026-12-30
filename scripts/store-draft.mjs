// Alleen een nog niet ingediende, Nederlandse iOS-vermelding. Nooit indienen of publiceren.
import { readFileSync } from 'node:fs';
import { strict as assert } from 'node:assert';

// De reparatieversie volgt de indeling van de eerste uitgave.
const winter = ['2.23.0','2.23.1'];

export function fields() {
  const md = readFileSync('docs/app-store/metadata.md', 'utf8');
  const appVersion = readFileSync('apple/project.yml', 'utf8').match(/MARKETING_VERSION: "([\d.]+)"/)[1];
  // De winkelversie staat in de winkeltekst. Een interne testversie mag daarop voorlopen, nooit achterlopen.
  const version = md.match(/^# App Store-metadata Skikaart ([\d.]+)\n/)[1];
  assert.ok(appVersion.localeCompare(version, 'en', {numeric:true}) >= 0, 'App loopt achter op de winkelversie');
  const sections = [...md.matchAll(/```\n([\s\S]*?)\n```/g)].map(m => m[1]);
  assert.equal(sections.length, 5);
  const [promotionalText, description, keywords, notes, whatsNew] = sections;
  const row = key => md.split('\n').find(line => line.startsWith('| ' + key + ' |')).split('|')[2].trim();
  const subtitle = row('Ondertitel');
  for (const [s, n] of [[subtitle,30],[promotionalText,170],[description,4000],[keywords,100],[notes,4000],[whatsNew,4000]]) {
    assert.ok(s.length > 0 && Buffer.byteLength(s) <= n, 'Controleer veldlengte ' + n);
  }
  const supportUrl = row('Support-URL');
  const privacyPolicyUrl = row('Privacybeleid-URL');
  assert.equal(supportUrl, 'https://ski-app.skikaart.workers.dev/support');
  assert.equal(privacyPolicyUrl, 'https://ski-app.skikaart.workers.dev/privacy');
  return {version, name:row('Naam'), copyright:row('Copyright'), info:{subtitle, privacyPolicyUrl},
    listing:{promotionalText,description,keywords,supportUrl}, notes, whatsNew};
}

export async function prepareDraft(appId, request, mode) {
  const f = fields();
  const report = (...values) => console.log('Concept ·', ...values);
  if (mode === 'update') {
    const {prepareUpdate} = await import('./store-update.mjs');
    return prepareUpdate(appId, request, f);
  }
  const read = async (path, params = {}) => (await request(path,params)).data;
  function one(rows, test) {
    const matches = rows.filter(test);
    assert.equal(matches.length, 1, 'Verwacht één passend concept of één Nederlandse lokalisatie');
    return matches[0];
  }
  const prefix = 'apps/' + appId + '/';
  const version = one(await read(prefix+'appStoreVersions',{'filter[platform]':'IOS'}),
    v => v.attributes.appStoreState === 'PREPARE_FOR_SUBMISSION');
  const update222 = ['2.22.0','2.22.1','2.22.2'].includes(version.attributes.versionString) && winter.includes(f.version);
  assert.ok(update222 || ['1.0', f.version].includes(version.attributes.versionString),'Ander versienummer, geen wijzigingen');
  const app = one(await read(prefix+'appInfos',{include:'primaryCategory,secondaryCategory'}),
    i => i.attributes.appStoreState === 'PREPARE_FOR_SUBMISSION' || i.attributes.state === 'PREPARE_FOR_SUBMISSION');
  const locale = i => i.attributes.locale === 'nl-NL';
  const vpath = 'appStoreVersions/'+version.id+'/';
  const loc = one(await read(vpath+'appStoreVersionLocalizations'),locale);
  const info = one(await read('appInfos/'+app.id+'/appInfoLocalizations'),locale);
  if (mode === 'markets') {
    assert.ok(winter.includes(f.version));
    assert.equal(version.attributes.versionString,f.version);
    assert.equal(version.attributes.releaseType,'MANUAL');
    const {prepareMarkets}=await import('./store-markets.mjs');
    return prepareMarkets(appId,request);
  }
  if (mode === 'images') {
    assert.equal(version.attributes.versionString, f.version);
    const {uploadScreens} = await import('./store-images.mjs');
    return uploadScreens(loc.id,request);
  }
  assert.equal(mode, 'text');
  const patch = async (item, attributes, relationships) => {
    const changed = Object.keys(attributes).length || relationships;
    if (changed) await request(item.type+'/'+item.id, {}, 'PATCH',
      {type:item.type,id:item.id,attributes:Object.keys(attributes).length ? attributes : undefined,relationships});
    const result = await read(item.type+'/'+item.id);
    for(const [key,value] of Object.entries(attributes)) assert.ok(result.attributes[key] === value,'Controleer '+key);
    report(item.type, changed ? 'opgeslagen en gecontroleerd' : 'behouden');
  };
  function empty(item, values) {
    return Object.fromEntries(Object.entries(values).filter(([key,value]) => {
      const current = item.attributes[key];
      if (current?.trim() && current !== value) report('afwijkende bestaande tekst behouden', key);
      return !current?.trim();
    }));
  }
  await patch(version,{...empty(version,{copyright:f.copyright}),versionString:f.version,releaseType:'MANUAL'});
  await patch(loc, empty(loc,f.listing));
  await patch(info, empty(info,f.info));
  const rel = {};
  for(const [key,id] of [['primaryCategory','NAVIGATION'],['secondaryCategory','SPORTS']]) {
    if (app.relationships[key]?.data === null) rel[key] = {data:{type:'appCategories',id}};
  }
  if(Object.keys(rel).length) await patch(app,{},rel);
  const verified = await read('appInfos/'+app.id,{include:'primaryCategory,secondaryCategory'});
  report('Categorieën', ...['primaryCategory','secondaryCategory'].map(k=>verified.relationships[k]?.data?.id ?? 'leeg'));
  const review = await read(vpath+'appStoreReviewDetail');
  if (review) {
    await patch(review,empty(review,{notes:f.notes}));
  } else {
    await request('appStoreReviewDetails',{},'POST',{type:'appStoreReviewDetails',attributes:{notes:f.notes,demoAccountRequired:false},
      relationships:{appStoreVersion:{data:{type:version.type,id:version.id}}}});
  }
  const reviewInfo = await read(vpath+'appStoreReviewDetail');
  assert.ok(reviewInfo?.attributes?.notes?.trim(),'Reviewnotities ontbreken');
  report('Reviewnotities aanwezig. Ontbrekende velden', ['contactFirstName','contactLastName','contactEmail','contactPhone']
    .filter(key=>!reviewInfo.attributes[key]).join(', ') || 'geen');
  if (winter.includes(f.version)) {
    const path = 'appInfos/'+app.id+'/ageRatingDeclaration';
    const rating = await read(path);
    assert.equal(rating.type, 'ageRatingDeclarations');
    const answers = JSON.parse(readFileSync('docs/app-store/leeftijd.json','utf8'));
    const entries = Object.entries(answers);
    if (entries.some(([key,val])=>rating.attributes[key] != null && rating.attributes[key] !== val)) {
      report('Bestaande afwijkende leeftijdsantwoorden behouden. Handmatig controleren.');
      return;
    }
    const attributes = Object.fromEntries(entries.filter(([key])=>rating.attributes[key] == null));
    if (Object.keys(attributes).length) {
      await request(rating.type+'/'+rating.id, {}, 'PATCH', {type:rating.type,id:rating.id,attributes});
    }
    const verifiedRating = await read(path);
    for(const [key,value] of entries) assert.equal(verifiedRating.attributes[key],value,key);
    report('Leeftijdsantwoorden gecontroleerd', entries.length);
  }
}

// Alleen een nog niet ingediende, Nederlandse iOS-vermelding. Nooit indienen of publiceren.
import { createHash, privateDecrypt } from 'node:crypto';
import { readFileSync } from 'node:fs';
import { strict as assert } from 'node:assert';

export function fields() {
  const md = readFileSync('docs/app-store/metadata.md', 'utf8');
  const version = readFileSync('apple/project.yml', 'utf8').match(/MARKETING_VERSION: "([\d.]+)"/)[1];
  assert.ok(md.startsWith('# App Store-metadata Skikaart ' + version + '\n'));
  const sections = [...md.matchAll(/```\n([\s\S]*?)\n```/g)].map(m => m[1]);
  assert.equal(sections.length, 4);
  const [promotionalText, description, keywords, notes] = sections;
  const row = key => md.split('\n').find(line => line.startsWith('| ' + key + ' |')).split('|')[2].trim();
  const subtitle = row('Ondertitel');
  for (const [s, n] of [[subtitle,30],[promotionalText,170],[description,4000],[keywords,100],[notes,4000]]) {
    assert.ok(s.length > 0 && Buffer.byteLength(s) <= n, 'Controleer veldlengte ' + n);
  }
  const supportUrl = row('Support-URL');
  const privacyPolicyUrl = row('Privacybeleid-URL');
  assert.equal(supportUrl, 'https://ski-app.skikaart.workers.dev/support');
  assert.equal(privacyPolicyUrl, 'https://ski-app.skikaart.workers.dev/privacy');
  return {version, copyright:row('Copyright'), info:{subtitle, privacyPolicyUrl},
    listing:{promotionalText,description,keywords,supportUrl}, notes};
}

export async function prepareDraft(appId, request, mode) {
  const f = fields();
  const report = (...values) => console.log('Concept ·', ...values);
  const read = async (path, params = {}) => (await request(path,params)).data;
  function one(rows, test) {
    const matches = rows.filter(test);
    assert.equal(matches.length, 1, 'Verwacht één passend concept of één Nederlandse lokalisatie');
    return matches[0];
  }
  const prefix = 'apps/' + appId + '/';
  const version = one(await read(prefix+'appStoreVersions',{'filter[platform]':'IOS'}),
    v => v.attributes.appStoreState === 'PREPARE_FOR_SUBMISSION');
  const update219 = version.attributes.versionString === '2.19.0' && f.version === '2.20.0';
  assert.ok(update219 || ['1.0', f.version].includes(version.attributes.versionString),'Ander versienummer, geen wijzigingen');
  const app = one(await read(prefix+'appInfos',{include:'primaryCategory,secondaryCategory'}),
    i => i.attributes.appStoreState === 'PREPARE_FOR_SUBMISSION' || i.attributes.state === 'PREPARE_FOR_SUBMISSION');
  const locale = i => i.attributes.locale === 'nl-NL';
  const vpath = 'appStoreVersions/'+version.id+'/';
  const loc = one(await read(vpath+'appStoreVersionLocalizations'),locale);
  const info = one(await read('appInfos/'+app.id+'/appInfoLocalizations'),locale);
  if (mode === 'contact') {
    assert.equal(version.attributes.versionString, f.version);
    const review = await read(vpath+'appStoreReviewDetail');
    const keys = ['contactFirstName','contactLastName','contactEmail','contactPhone'];
    const dir = process.env.RUNNER_TEMP;
    const values = JSON.parse(privateDecrypt({key: readFileSync(dir+'/one.pem'),oaepHash:'sha256'},
      readFileSync(dir+'/reply.bin')).toString());
    assert.ok(Array.isArray(values) && values.length===4 && values.every(v=>typeof v==='string' && v.trim()));
    assert.ok(keys.every((k,i)=>!review.attributes[k] || review.attributes[k]===values[i]),'Ander contact aanwezig');
    const attrs = Object.fromEntries(keys.map((k,i)=>[k,values[i]]));
    const type = 'appStoreReviewDetails';
    await request(type+'/'+review.id,{},'PATCH',{type,id:review.id,attributes:{...attrs,notes:f.notes}});
    const saved = await read(vpath+'appStoreReviewDetail');
    assert.ok(keys.every((k,i)=>saved.attributes[k]===values[i]) && saved.attributes.notes===f.notes,'Controleer contactgegevens');
    report('Alle vier contactvelden en reviewnotities bevestigd');
    return;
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
  // Alleen de exacte eigen teksten van het vorige concept mogen worden bijgewerkt.
  const previous = {
    notes:'f57d71b6940202a498f5d8f1d5f3c36b59f2565842fb8c9a2eb4d8bff9a9848a',
    description:'1f2d3958b2d1c12539af2db4c290a9eda798dae3dd4964f121519c704525d9a1',
  };
  function empty(item, values) {
    return Object.fromEntries(Object.entries(values).filter(([key,value]) => {
      const current = item.attributes[key];
      if (f.version === '2.20.0' && current && previous[key] &&
          createHash('sha256').update(current).digest('hex') === previous[key]) return true;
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
}

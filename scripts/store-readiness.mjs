import { fields } from './store-draft.mjs';
// Alleen leesverzoeken. Toon nooit de inhoud van contactvelden, notities of aanmeldgegevens.
export async function inspectStore(appId, get) {
  const expected = fields();
  const compare = (values, reference) => {
    const normalize = s => (s ?? '').replaceAll('\r\n','\n').trim().normalize('NFC');
    const changes = Object.keys(reference).filter(k=>normalize(values[k])!==normalize(reference[k]));
    if (changes.length) console.log('App Store · Afwijkende velden',changes.join(', '));
    else console.log('App Store · Teksten gelijk',Object.keys(reference).join(', '));
  };
  const present = value => typeof value === 'string' && value.trim().length > 0;
  const check = (item, keys) => {
    const missing = keys.filter(key => !present(item[key]));
    return missing.length ? 'ontbreekt ' + missing.join(', ') : 'ingevuld';
  };
  const report = (...values) => console.log('App Store ·', ...values);
  async function rows(resource, params = {}) {
    try {
      const result = await get(resource, params);
      return result.data;
    } catch (error) {
      report(resource.split('/').at(-1), 'niet gecontroleerd', error.message.match(/HTTP \d{3}/)?.[0] ?? '');
      return null;
    }
  }
  const app = await rows('apps/' + appId, { 'fields[apps]': 'contentRightsDeclaration' });
  report('Inhoud van derden', app?.attributes?.contentRightsDeclaration ?? 'geen verklaring bevestigd');
  const [pricing, markets] = await Promise.all(['appPriceSchedule','appAvailabilityV2']
    .map(key => rows('apps/' + appId + '/' + key)));
  report('Prijsregeling', pricing?.id ? 'aanwezig' : 'niet bevestigd', '· beschikbaarheidsinstellingen', markets?.id ? 'aanwezig' : 'niet bevestigd');
  if (pricing?.id) {
    const today = new Date().toISOString().slice(0,10);
    for (const [region,kind] of [['NLD','manualPrices'],['BEL','automaticPrices']]) {
      try {
        const {data, included} = await get('appPriceSchedules/'+encodeURIComponent(pricing.id)+'/'+kind, {
          'filter[territory]':region, include:'appPricePoint', limit:200,
        });
        const price = data.find(({attributes: p}) => (!p.startDate || p.startDate <= today) && (!p.endDate || p.endDate > today));
        const id = price?.relationships?.appPricePoint?.data?.id;
        const amount = included?.find(p=>p.type==='appPricePoints' && p.id===id)?.attributes?.customerPrice;
        if (typeof amount === 'string' && amount.trim() && Number.isFinite(Number(amount))) {
          report('Prijs',region, Number(amount) === 0 ? 'gratis' : 'betaald');
          continue;
        }
      } catch (error) {
        report('Prijs',region, kind, 'niet gecontroleerd', error.message.match(/HTTP \d{3}/)?.[0] ?? '');
      }
    }
  }
  if (markets?.id) {
    const countries = await rows('/v2/appAvailabilities/'+encodeURIComponent(markets.id)+'/territoryAvailabilities', {
      include:'territory', limit:200,
    });
    for (const code of ['NLD','BEL','AUT']) {
      const country = countries?.find(c=>c.relationships?.territory?.data?.id===code);
      report('Beschikbaarheid',code,country?.attributes?.available ?? 'onbekend');
    }
  }
  const versions = await rows('apps/' + appId + '/appStoreVersions', {
    'filter[platform]': 'IOS', limit: 5,
    'fields[appStoreVersions]': 'versionString,appStoreState,copyright,releaseType',
  });
  if (versions?.length === 0) report('Nog geen iOS-versie');
  for (const {id, attributes: v} of versions ?? []) {
    report('iOS', v.versionString, v.appStoreState, v.releaseType, check(v, ['copyright']));
    if (!['PREPARE_FOR_SUBMISSION', 'DEVELOPER_REJECTED', 'METADATA_REJECTED', 'REJECTED'].includes(v.appStoreState)) continue;
    const prefix = 'appStoreVersions/' + id + '/';
    const locales = await rows(prefix + 'appStoreVersionLocalizations', {
      'fields[appStoreVersionLocalizations]': 'locale,description,keywords,supportUrl,promotionalText',
    });
    if (locales?.length === 0) report('Nog geen taal voor deze versie');
    for (const {id: locId, attributes: loc} of locales ?? []) {
      if (v.versionString===expected.version && loc.locale==='nl-NL') compare(loc,expected.listing);
      report(loc.locale, check(loc, ['description','keywords','supportUrl']));
      const sets = await rows('appStoreVersionLocalizations/' + locId + '/appScreenshotSets', {
        include: 'appScreenshots', 'fields[appScreenshotSets]': 'screenshotDisplayType,appScreenshots',
        'fields[appScreenshots]': 'assetDeliveryState',
      });
      if (sets?.length === 0) report(loc.locale, 'geen schermafbeeldingen');
      for (const set of sets ?? []) {
        const images = await rows('appScreenshotSets/'+set.id+'/appScreenshots', {
          'fields[appScreenshots]':'assetDeliveryState',limit:20,
        });
        report(loc.locale, set.attributes.screenshotDisplayType,'verwerkt',
               images?.filter(i=>i.attributes.assetDeliveryState?.state==='COMPLETE').length ?? 'onbekend','van',
               set.relationships?.appScreenshots?.data?.length ?? 'onbekend');
      }
    }
    const review = await rows(prefix + 'appStoreReviewDetail', {
      'fields[appStoreReviewDetails]': 'contactFirstName,contactLastName,contactEmail,contactPhone,notes,demoAccountRequired',
    });
    if (review && v.versionString===expected.version) {
      compare(review.attributes,{notes:expected.notes});
      report('Demoaccount vereist',review.attributes.demoAccountRequired ?? 'open');
    }
    if (review) report('App Review', check(review.attributes, ['contactFirstName','contactLastName','contactEmail','contactPhone','notes']));
    const build = await rows(prefix + 'relationships/build');
    if (build !== undefined) report('Build', build ? 'gekoppeld' : 'geen koppeling bevestigd');
  }
  const infos = await rows('apps/' + appId + '/appInfos', { include: 'primaryCategory' });
  for (const info of infos ?? []) {
    const rating = await rows('appInfos/' + info.id + '/ageRatingDeclaration');
    const indicators = ['messagingAndChat','sharedLocation','userGeneratedContent','healthOrWellnessTopics'];
    report('Leeftijd Apple',info.attributes.appStoreAgeRating ?? 'open');
    report('Leeftijdsverklaring', ...indicators.map(key => key + '=' + (rating?.attributes?.[key] ?? 'open')));
    report('App-informatie', info.attributes.appStoreState, info.relationships?.primaryCategory?.data ? 'categorie aanwezig' : 'controleer categorie');
    const locales = await rows('appInfos/' + info.id + '/appInfoLocalizations', {
      'fields[appInfoLocalizations]': 'locale,name,subtitle,privacyPolicyUrl',
    });
    for (const {attributes: loc} of locales ?? []) {
      if (loc.locale==='nl-NL' && /skikaart/i.test(loc.name) && /^[^@0-9\r\n]{1,30}$/.test(loc.name)) report('Winkelnaam',loc.name);
      if (loc.locale==='nl-NL') compare(loc,{name:'Skikaart',...expected.info});
      report(loc.locale, check(loc, ['name','subtitle','privacyPolicyUrl']));
    }
  }
}

// Alleen leesverzoeken. Toon nooit de inhoud van contactvelden, notities of aanmeldgegevens.
export async function inspectStore(appId, get) {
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
    .map(key => rows('apps/' + appId + '/relationships/' + key)));
  report('Prijsregeling', pricing?.id ? 'aanwezig' : 'niet bevestigd', '· beschikbaarheidsinstellingen', markets?.id ? 'aanwezig' : 'niet bevestigd');
  const versions = await rows('apps/' + appId + '/appStoreVersions', {
    'filter[platform]': 'IOS', limit: 5,
    'fields[appStoreVersions]': 'versionString,appStoreState,copyright',
  });
  if (versions?.length === 0) report('Nog geen iOS-versie');
  for (const {id, attributes: v} of versions ?? []) {
    report('iOS', v.versionString, v.appStoreState, check(v, ['copyright']));
    if (!['PREPARE_FOR_SUBMISSION', 'DEVELOPER_REJECTED', 'METADATA_REJECTED', 'REJECTED'].includes(v.appStoreState)) continue;
    const prefix = 'appStoreVersions/' + id + '/';
    const locales = await rows(prefix + 'appStoreVersionLocalizations', {
      'fields[appStoreVersionLocalizations]': 'locale,description,keywords,supportUrl',
    });
    if (locales?.length === 0) report('Nog geen taal voor deze versie');
    for (const {id: locId, attributes: loc} of locales ?? []) {
      report(loc.locale, check(loc, ['description','keywords','supportUrl']));
      const sets = await rows('appStoreVersionLocalizations/' + locId + '/appScreenshotSets', {
        include: 'appScreenshots', 'fields[appScreenshotSets]': 'screenshotDisplayType,appScreenshots',
        'fields[appScreenshots]': 'assetDeliveryState',
      });
      if (sets?.length === 0) report(loc.locale, 'geen schermafbeeldingen');
      for (const set of sets ?? []) {
        report(loc.locale, set.attributes.screenshotDisplayType, 'schermafbeeldingen',
               set.relationships?.appScreenshots?.data?.length ?? 'onbekend');
      }
    }
    const review = await rows(prefix + 'appStoreReviewDetail', {
      'fields[appStoreReviewDetails]': 'contactFirstName,contactLastName,contactEmail,contactPhone,notes',
    });
    if (review) report('App Review', check(review.attributes, ['contactFirstName','contactLastName','contactEmail','contactPhone','notes']));
    const build = await rows(prefix + 'relationships/build');
    if (build !== undefined) report('Build', build ? 'gekoppeld' : 'geen koppeling bevestigd');
  }
  const infos = await rows('apps/' + appId + '/appInfos', { include: 'primaryCategory' });
  for (const info of infos ?? []) {
    const rating = await rows('appInfos/' + info.id + '/ageRatingDeclaration');
    const indicators = ['messagingAndChat','sharedLocation','userGeneratedContent','healthOrWellnessTopics'];
    report('Leeftijdsverklaring', ...indicators.map(key => key + '=' + (rating?.attributes?.[key] ?? 'open')));
    report('App-informatie', info.attributes.appStoreState, info.relationships?.primaryCategory?.data ? 'categorie aanwezig' : 'controleer categorie');
    const locales = await rows('appInfos/' + info.id + '/appInfoLocalizations', {
      'fields[appInfoLocalizations]': 'locale,name,subtitle,privacyPolicyUrl',
    });
    for (const {attributes: loc} of locales ?? []) {
      report(loc.locale, check(loc, ['name','subtitle','privacyPolicyUrl']));
    }
  }
}

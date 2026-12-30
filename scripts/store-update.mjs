import { strict as assert } from 'node:assert';

// Zet een update van de gepubliceerde app klaar als concept. Dient nooit in en geeft nooit vrij.
const finished = ['READY_FOR_SALE', 'REPLACED_WITH_NEW_VERSION', 'REMOVED_FROM_SALE', 'DEVELOPER_REMOVED_FROM_SALE'];

export async function prepareUpdate(appId, request, { version, copyright, whatsNew }) {
  const report = (...values) => console.log('Update ·', version, ...values);
  const read = async (path, params = {}) => (await request(path, params)).data;
  const versions = await read('apps/' + appId + '/appStoreVersions', { 'filter[platform]': 'IOS', limit: 50 });
  assert.ok(versions.some(v => v.attributes.appStoreState === 'READY_FOR_SALE'), 'Er staat nog geen versie in de App Store');
  const open = versions.filter(v => !finished.includes(v.attributes.appStoreState));
  assert.ok(open.length <= 1, 'Meer dan één lopende versie');
  let draft = open[0];
  if (draft) {
    assert.equal(draft.attributes.versionString, version, 'Er staat al een ander concept klaar');
    assert.equal(draft.attributes.appStoreState, 'PREPARE_FOR_SUBMISSION', 'Deze versie is al ingediend');
    report('concept bestaat al');
  } else {
    draft = (await request('appStoreVersions', {}, 'POST', {
      type: 'appStoreVersions',
      attributes: { platform: 'IOS', versionString: version, copyright, releaseType: 'MANUAL' },
      relationships: { app: { data: { type: 'apps', id: appId } } },
    })).data;
    report('concept aangemaakt');
  }
  const prefix = 'appStoreVersions/' + draft.id + '/';

  // Apple neemt de teksten en beelden van de vorige versie over. Alleen het nieuws is nog leeg.
  const dutch = async () => {
    const rows = (await read(prefix + 'appStoreVersionLocalizations')).filter(l => l.attributes.locale === 'nl-NL');
    assert.equal(rows.length, 1, 'Nederlandse vermelding niet eenduidig gevonden');
    return rows[0];
  };
  const loc = await dutch();
  if (loc.attributes.whatsNew?.trim()) {
    report('nieuwstekst', loc.attributes.whatsNew === whatsNew ? 'staat goed' : 'wijkt af en is behouden');
  } else {
    await request(loc.type + '/' + loc.id, {}, 'PATCH', { type: loc.type, id: loc.id, attributes: { whatsNew } });
    assert.equal((await dutch()).attributes.whatsNew, whatsNew, 'Nieuwstekst niet bevestigd');
    report('nieuwstekst opgeslagen en gecontroleerd');
  }

  const [build] = await read('builds', {
    'filter[app]': appId, 'filter[preReleaseVersion.version]': version, 'filter[processingState]': 'VALID',
    'filter[expired]': 'false', sort: '-uploadedDate', limit: 1,
  });
  const link = prefix + 'relationships/build';
  const current = await read(link);
  if (current) {
    report('build', current.id === build?.id ? build.attributes.version + ' is gekoppeld' : 'andere keuze behouden');
  } else if (build) {
    await request(link, {}, 'PATCH', { type: 'builds', id: build.id });
    assert.equal((await read(link))?.id, build.id, 'Build niet bevestigd');
    report('build', build.attributes.version, 'gekoppeld en gecontroleerd');
  } else {
    report('nog geen verwerkte build');
  }
}

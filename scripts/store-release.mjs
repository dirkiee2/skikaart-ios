import { strict as assert } from 'node:assert';

// Geeft een door Apple goedgekeurde versie vrij. Zonder release controleert dit alleen.
// target is versie/build, bijvoorbeeld 2.23.0/130. Alles moet kloppen voordat er iets gebeurt.
export async function releaseVersion(app, request, target, release, wait = ms => new Promise(r => setTimeout(r, ms))) {
  const [, version, number] = /^(\d+\.\d+\.\d+)\/(\d+)$/.exec(target ?? '') ?? [];
  assert.ok(version, 'Geef versie/build op, bijvoorbeeld 2.23.0/130');
  const read = async () => {
    const { data, included = [] } = await request('apps/' + app + '/appStoreVersions', {
      'filter[platform]': 'IOS', 'filter[versionString]': version, include: 'build,appStoreVersionPhasedRelease',
    });
    assert.equal(data.length, 1, 'Versie ' + version + ' niet eenduidig gevonden');
    const find = ref => included.find(item => item.type === ref?.type && item.id === ref?.id);
    const { attributes, relationships = {}, id } = data[0];
    return { id, state: attributes.appStoreState, detail: attributes.appVersionState, type: attributes.releaseType,
      build: find(relationships.build?.data)?.attributes.version,
      phased: Boolean(relationships.appStoreVersionPhasedRelease?.data) };
  };
  const show = found => console.log('App Store · Vrijgave', version, 'build', found.build ?? 'onbekend',
    found.state, found.detail ?? '', found.type, 'gefaseerd', found.phased);
  let found = await read();
  show(found);
  assert.equal(found.build, number, 'Er hangt een andere build aan deze versie');
  if (!release) return found.state;
  assert.equal(found.state, 'PENDING_DEVELOPER_RELEASE', 'Deze versie wacht niet op vrijgave');
  // Komt er geen antwoord, dan beslist de stand hieronder of het verzoek is aangekomen.
  await request('appStoreVersionReleaseRequests', {}, 'POST', {
    type: 'appStoreVersionReleaseRequests',
    relationships: { appStoreVersion: { data: { type: 'appStoreVersions', id: found.id } } },
  }).then(() => console.log('Vrijgave aangenomen door Apple'), error => {
    if (error.name !== 'TimeoutError') throw error;
    console.log('Vrijgave zonder antwoord van Apple');
  });
  for (let i = 0; i < 6 && found.state === 'PENDING_DEVELOPER_RELEASE'; i++) {
    await wait(10000);
    found = await read();
  }
  show(found);
  assert.notEqual(found.state, 'PENDING_DEVELOPER_RELEASE', 'Apple heeft de vrijgave nog niet bevestigd');
  return found.state;
}

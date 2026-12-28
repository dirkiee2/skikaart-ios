import { test } from 'vitest';
import assert from 'node:assert/strict';
import { prepareDraft, fields } from './store-draft.mjs';

const target = fields().version;

function mock({ open, whatsNew, attached, builds = [{ type: 'builds', id: 'b9', attributes: { version: '150' } }] } = {}) {
  const row = (id, versionString, appStoreState) =>
    ({ type: 'appStoreVersions', id, attributes: { versionString, appStoreState, releaseType: 'MANUAL' } });
  const versions = [row('1', '2.22.9', 'REPLACED_WITH_NEW_VERSION'), row('2', '2.23.0', 'READY_FOR_SALE')];
  if (open) versions.push(row('3', open[0], open[1]));
  const loc = { type: 'appStoreVersionLocalizations', id: 'l', attributes: { locale: 'nl-NL', description: 'Eigen tekst', whatsNew } };
  let build = attached ? { type: 'builds', id: attached } : null;
  const writes = [];
  const request = async (path, params, method = 'GET', body) => {
    if (method !== 'GET') writes.push(method + ' ' + path);
    if (path === 'apps/test/appStoreVersions') return { data: versions };
    if (path === 'appStoreVersions' && method === 'POST') {
      assert.equal(body.relationships.app.data.id, 'test');
      const made = { ...row('3', body.attributes.versionString, 'PREPARE_FOR_SUBMISSION'), attributes: { ...body.attributes, appStoreState: 'PREPARE_FOR_SUBMISSION' } };
      versions.push(made);
      return { data: made };
    }
    if (path === 'appStoreVersions/3/appStoreVersionLocalizations') return { data: [loc] };
    if (path === 'appStoreVersionLocalizations/l' && method === 'PATCH') { Object.assign(loc.attributes, body.attributes); return { data: loc }; }
    if (path === 'builds') { assert.equal(params['filter[preReleaseVersion.version]'], target); return { data: builds }; }
    if (path === 'appStoreVersions/3/relationships/build') {
      if (method === 'PATCH') { build = body; return null; }
      return { data: build };
    }
    throw new Error('Onverwacht verzoek ' + method + ' ' + path);
  };
  return { request, writes, versions, loc, build: () => build };
}

test('update maakt één concept met handmatige vrijgave, tekst en build', async () => {
  const m = mock();
  await prepareDraft('test', m.request, 'update');
  await prepareDraft('test', m.request, 'update');
  const made = m.versions.filter(v => v.attributes.versionString === target);
  assert.equal(made.length, 1);
  assert.equal(made[0].attributes.releaseType, 'MANUAL');
  assert.equal(made[0].attributes.platform, 'IOS');
  assert.equal(m.loc.attributes.whatsNew, fields().whatsNew);
  assert.equal(m.loc.attributes.description, 'Eigen tekst');
  assert.equal(m.build().id, 'b9');
  // De tweede keer verandert er niets, en er wordt nooit iets ingediend.
  assert.deepEqual(m.writes, ['POST appStoreVersions', 'PATCH appStoreVersionLocalizations/l', 'PATCH appStoreVersions/3/relationships/build']);
});

test('update raakt niets aan bij een ander concept of na indiening', async () => {
  for (const open of [['2.24.0', 'PREPARE_FOR_SUBMISSION'], [target, 'WAITING_FOR_REVIEW'], [target, 'IN_REVIEW']]) {
    const m = mock({ open });
    await assert.rejects(prepareDraft('test', m.request, 'update'));
    assert.deepEqual(m.writes, []);
  }
});

test('update behoudt eigen tekst en een al gekozen build', async () => {
  const m = mock({ open: [target, 'PREPARE_FOR_SUBMISSION'], whatsNew: 'Eigen nieuws', attached: 'b1' });
  await prepareDraft('test', m.request, 'update');
  assert.deepEqual(m.writes, []);
});

test('update zonder verwerkte build maakt het concept wel klaar', async () => {
  const m = mock({ builds: [] });
  await prepareDraft('test', m.request, 'update');
  assert.equal(m.build(), null);
  assert.equal(m.loc.attributes.whatsNew, fields().whatsNew);
});

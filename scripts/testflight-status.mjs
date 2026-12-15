// Alleen de verwerkingsstatus van Skikaart opvragen. Geen testernamen of uitnodigingen.
import { sign } from 'node:crypto';
import { appendFileSync } from 'node:fs';

const encode = value => Buffer.from(JSON.stringify(value)).toString('base64url');
const now = Math.floor(Date.now() / 1000);
const header = encode({ alg: 'ES256', kid: process.env.ASC_KEY_ID, typ: 'JWT' });
const payload = encode({
  iss: process.env.ASC_ISSUER_ID, iat: now, exp: now + 180, aud: 'appstoreconnect-v1',
});
const message = header + '.' + payload;
const signature = sign('sha256', Buffer.from(message), {
  key: process.env.ASC_KEY_P8, dsaEncoding: 'ieee-p1363',
}).toString('base64url');

async function get(resource, params) {
  const url = new URL(resource, 'https://api.appstoreconnect.apple.com/v1/');
  url.search = new URLSearchParams(params);
  const response = await fetch(url, {
    headers: { Authorization: 'Bearer ' + message + '.' + signature },
    redirect: 'error', signal: AbortSignal.timeout(20000),
  });
  if (!response.ok) throw new Error('App Store Connect ' + resource + ' HTTP ' + response.status);
  return response.json();
}

const { data: apps } = await get('apps', { 'filter[bundleId]': 'nl.skikaart.app' });
if (apps.length !== 1) throw new Error('Skikaart niet eenduidig gevonden in App Store Connect');
const { data: internal } = await get('betaGroups', {
  'filter[app]': apps[0].id, 'filter[isInternalGroup]': 'true',
  'fields[betaGroups]': 'isInternalGroup,hasAccessToAllBuilds',
});
for (const group of internal) {
  // Vraag alleen om het totale aantal interne testers, zonder hun profielgegevens.
  const members = await get('betaGroups/' + group.id + '/relationships/betaTesters', { limit: 1 });
  console.log('Interne groep · testers', members.meta?.paging?.total ?? 'onbekend',
    '· automatisch alle builds', group.attributes.hasAccessToAllBuilds);
}
const { data, included = [] } = await get('builds', {
  'filter[app]': apps[0].id, limit: 6, sort: '-uploadedDate',
  include: 'preReleaseVersion,buildBetaDetail,betaGroups',
  'fields[builds]': 'version,processingState,preReleaseVersion,buildBetaDetail,betaGroups',
  'fields[betaGroups]': 'isInternalGroup',
  'fields[preReleaseVersions]': 'version',
  'fields[buildBetaDetails]': 'internalBuildState,externalBuildState',
});
function attributes(ref) {
  return included.find(item => item.type === ref?.type && item.id === ref?.id)?.attributes ?? {};
}
const lines = [
  '| Versie | Build | Verwerking | Intern | Extern | Interne groepen |',
  '| --- | --- | --- | --- | --- | --- |',
];
for (const build of data) {
  const rel = build.relationships;
  const version = attributes(rel.preReleaseVersion?.data).version;
  const beta = attributes(rel.buildBetaDetail?.data);
  const internalGroups = rel.betaGroups?.data?.filter(ref => attributes(ref).isInternalGroup).length;
  const row = [version, build.attributes.version, build.attributes.processingState,
    beta.internalBuildState, beta.externalBuildState, internalGroups];
  lines.push('| ' + row.map(value => value ?? '–').join(' | ') + ' |');
}
const summary = lines.join('\n') + '\n';
console.log(summary);
if (process.env.GITHUB_STEP_SUMMARY) appendFileSync(process.env.GITHUB_STEP_SUMMARY, summary);

// Lees de status en vul desgewenst lege testinstructies voor één build in. Geen testernamen of uitnodigingen.
import { sign } from 'node:crypto';
import { appendFileSync, readFileSync } from 'node:fs';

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

async function request(resource, params, method = 'GET', data, included) {
  const url = new URL(resource, 'https://api.appstoreconnect.apple.com/v1/');
  url.search = new URLSearchParams(params);
  const response = await fetch(url, {
    method, body: data ? JSON.stringify({ data, included }) : undefined,
    headers: { 'Content-Type': 'application/json', Authorization: 'Bearer ' + message + '.' + signature },
    redirect: 'error', signal: AbortSignal.timeout(resource === 'appStoreVersionReleaseRequests' ? 120000 : 20000),
  });
  if (!response.ok) {
    const body = await response.json().catch(() => ({}));
    const details = (body.errors ?? []).map(e => [e.code, e.source?.pointer].filter(Boolean).join(' ')).join(', ');
    throw new Error('App Store Connect ' + resource.split('/')[0] + ' HTTP ' + response.status + ' ' + details);
  }
  return response.status === 204 ? null : response.json();
}

const { data: apps } = await request('apps', { 'filter[bundleId]': 'nl.skikaart.app' });
if (apps.length !== 1) throw new Error('Skikaart niet eenduidig gevonden in App Store Connect');
if (process.env.RELEASE_TARGET) {
  const {releaseVersion} = await import('./store-release.mjs');
  await releaseVersion(apps[0].id, request, process.env.RELEASE_TARGET, process.env.DRAFT_MODE === 'release');
} else if (process.env.DRAFT_MODE) {
  const {prepareDraft} = await import('./store-draft.mjs');
  await prepareDraft(apps[0].id, request, process.env.DRAFT_MODE);
} else {
// Een upload in verwerking staat soms nog niet in de lijst met builds.
try {
  const uploads = await request('apps/' + apps[0].id + '/buildUploads', {
    'filter[state]': 'PROCESSING,FAILED,COMPLETE', sort: '-uploadedDate', limit: 3,
    'fields[buildUploads]': 'cfBundleShortVersionString,cfBundleVersion,state',
  });
  for (const { attributes: upload } of uploads.data) {
    console.log('Upload', upload.cfBundleShortVersionString, upload.cfBundleVersion,
      upload.state?.state, (upload.state?.errors ?? []).map(error => error.code).join(', '));
  }
} catch (error) {
  console.warn('Geen uploadstatus beschikbaar.', error.message);
}

const { data: internal } = await request('betaGroups', {
  'filter[app]': apps[0].id, 'filter[isInternalGroup]': 'true',
  'fields[betaGroups]': 'isInternalGroup,hasAccessToAllBuilds',
});
for (const group of internal) {
  // Vraag alleen om het totale aantal interne testers, zonder hun profielgegevens.
  const members = await request('betaGroups/' + group.id + '/relationships/betaTesters', { limit: 1 });
  console.log('Interne groep · testers', members.meta?.paging?.total ?? 'onbekend',
    '· automatisch alle builds', group.attributes.hasAccessToAllBuilds);
}
const { data, included = [] } = await request('builds', {
  'filter[app]': apps[0].id, limit: 6, sort: '-uploadedDate',
  include: 'preReleaseVersion,buildBetaDetail,betaGroups',
  'fields[builds]': 'version,processingState,preReleaseVersion,buildBetaDetail,betaGroups,usesNonExemptEncryption,expired',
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
  if (data.indexOf(build) === 0) console.log('App Store · Recente build',build.attributes.version,
    'verlopen',build.attributes.expired ?? 'open','niet-vrijgestelde encryptie',build.attributes.usesNonExemptEncryption ?? 'open');
  let beta = attributes(rel.buildBetaDetail?.data);
  const internalGroups = rel.betaGroups?.data?.filter(ref => attributes(ref).isInternalGroup).length;
  // Bij een net verwerkte upload kunnen de relaties in de lijst nog ontbreken.
  // Lees in dat geval de individuele bronnen zonder testers of groepen te wijzigen.
  if (!process.env.NOTES_FOR_BUILD && build.attributes.processingState === 'VALID'
      && (!beta.internalBuildState || !internalGroups) && data.indexOf(build) < 2) {
    const prefix = 'builds/' + build.id;
    const inspect = async (path, params) => {
      try {
        return (await request(prefix + path, params)).data;
      } catch (error) {
        console.log('Controle build', build.attributes.version, path, error.message.match(/HTTP \d+/)?.[0] ?? 'niet beschikbaar');
        return null;
      }
    };
    const details = await inspect('/buildBetaDetail', {});
    const check = await inspect('', { 'fields[builds]': 'expired,usesNonExemptEncryption' });
    if (details) beta = details.attributes;
    console.log('Controle build', build.attributes.version, 'verlopen', check?.attributes?.expired ?? 'onbekend',
      'niet-vrijgestelde encryptie', check?.attributes?.usesNonExemptEncryption ?? 'onbekend',
      'interne status', beta.internalBuildState ?? 'nog geen', 'interne groepen', internalGroups ?? 'onbekend');
  }
  const row = [version, build.attributes.version, build.attributes.processingState,
    beta.internalBuildState, beta.externalBuildState, internalGroups];
  lines.push('| ' + row.map(value => value ?? '–').join(' | ') + ' |');
}
const summary = lines.join('\n') + '\n';
console.log(summary);
if (process.env.GITHUB_STEP_SUMMARY) appendFileSync(process.env.GITHUB_STEP_SUMMARY, summary);

const buildNumber = process.env.NOTES_FOR_BUILD;
if (buildNumber) {
  const matches = data.filter(b => b.attributes.version === buildNumber && b.attributes.processingState === 'VALID');
  if (matches.length !== 1) throw new Error('Geen unieke, verwerkte build in de laatste zes uploads');
  const build = matches[0];
  const version = attributes(build.relationships.preReleaseVersion.data).version;
  const section = readFileSync('docs/testflight-winter.md', 'utf8').split(/^## /m)
    .find(text => text.startsWith(version + ' · '));
  const whatsNew = section?.split('\n').filter(line => /^\d+\. /.test(line)).join('\n\n');
  if (!whatsNew || whatsNew.length > 4000) throw new Error('Controleer de instructies voor ' + version);
  const locale = 'nl-NL';
  const type = 'betaBuildLocalizations';
  const findNotes = async () => {
    const result = await request('builds/' + build.id + '/' + type, { limit: 50 });
    return result.data.find(item => item.attributes.locale === locale);
  };
  const existing = await findNotes();
  if (existing?.attributes.whatsNew?.trim()) {
    console.log('Bestaande instructies behouden voor', version, buildNumber);
  } else {
    if (existing) {
      await request(type + '/' + existing.id, {}, 'PATCH', {
        type, id: existing.id, attributes: { whatsNew },
      });
    } else {
      await request(type, {}, 'POST', {
        type, attributes: { locale, whatsNew },
        relationships: { build: { data: { type: 'builds', id: build.id } } },
      });
    }
    const saved = await findNotes();
    if (saved?.attributes.whatsNew !== whatsNew) throw new Error('Testinstructies niet bevestigd');
    console.log('Nederlandse instructies bevestigd voor', version, buildNumber);
  }
}

if (!buildNumber) {
  const { inspectStore } = await import('./store-readiness.mjs');
  await inspectStore(apps[0].id, (resource, params) => request(resource, params, 'GET'));
}

// Log uitsluitend aantallen en vaste technische trefwoorden, nooit het rapport of de tester.
if (process.env.CRASHES_FOR_BUILD) {
  const match = data.find(build => build.attributes.version === process.env.CRASHES_FOR_BUILD);
  if (!match) throw new Error('Geen recente build gevonden met dit nummer.');
  const crashes = await request('apps/' + apps[0].id + '/betaFeedbackCrashSubmissions', {
    'filter[build]': match.id, 'fields[betaFeedbackCrashSubmissions]': 'devicePlatform', limit: 5,
  });
  console.log('Gedeelde crashrapporten voor build', match.attributes.version,
    crashes.meta?.paging?.total ?? crashes.data.length);
  for (const crash of crashes.data) {
    try {
      const result = await request('betaFeedbackCrashSubmissions/' + crash.id + '/crashLog', {
        'fields[betaCrashLogs]': 'logText',
      });
      const log = result.data?.attributes?.logText ?? '';
      const markers = ['SkikaartWatch', 'WatchConnectivity', 'WCSession', 'PhoneLink', 'WatchLink',
        'dispatch_assert_queue_fail', 'swift_task_checkIsolated', 'swift_task_isCurrentExecutor',
        'EXC_BREAKPOINT', 'EXC_BAD_ACCESS', 'SIGABRT', 'SIGTRAP', 'NSInvalidArgumentException',
        'EXC_RESOURCE', '0x8badf00d', 'SwiftUI', 'AttributeGraph'];
      console.log('Crashsignalen', markers.filter(marker => log.includes(marker)).join(', ') || 'geen herkend');
    } catch (error) {
      console.log('Crashrapport niet beschikbaar', error.message.match(/HTTP \d+/)?.[0] ?? '');
    }
  }
}

}

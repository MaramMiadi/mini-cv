// Check consistency of archived reports. This does not replace live Cosign verification.
const fs = require('node:fs');
const assert = require('node:assert/strict');
const read = file => fs.readFileSync(file, 'utf8');
const revision = read('evidence/revisions.txt').match(/^after=([a-f0-9]{40})$/m)[1];
const md = read('README.md');
for (let q = 70; q <= 105; q++) assert(md.includes('**Q' + q + ' '), 'Missing Q' + q);
for (const [, file] of md.matchAll(/\]\((?!https:)([^)]+)\)/g)) assert(fs.existsSync(file), file);
for (const name of ['frontend','api']) {
  const dir = 'evidence/' + name + '/';
  const report = file => JSON.parse(read(dir + file + '.json'));
  const sbom = JSON.parse(read('evidence/' + name + '.spdx.json'));
  assert(sbom.spdxVersion && sbom.packages.length);
  const digest = read(dir + 'inspect.txt').match(/^Digest:\s+(sha256:[a-f0-9]{64})$/m)[1];
  assert(report('verified').some(v => v.critical.image['docker-manifest-digest'] === digest));
  assert.match(read(dir + 'unsigned.txt'), /no signatures found/);
  for (const arch of ['amd64', 'arm64']) {
    const source = report('provenance')['linux/' + arch].SLSA;
    assert(JSON.stringify(source).includes(revision));
    assert(report('index').manifests.some(m => m.platform.os === 'linux' && m.platform.architecture === arch));
  }
  console.log(name, sbom.packages.length, digest);
}

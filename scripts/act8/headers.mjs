// Compare only the repository's trusted Next.js configuration, without HTTP requests.
import { execFileSync } from 'node:child_process';
import { stripTypeScriptTypes } from 'node:module';
import assert from 'node:assert/strict';

for (const revision of ['dc9bc46316da9bc90aaa8a1b49081fd67477a45d', 'dd0cf5970ad678d6a193966d32f02b807fd0afa5']) {
  const source = execFileSync('git', ['show', revision + ':nextjs-cv/next.config.ts'], {encoding:'utf8'});
  const js = stripTypeScriptTypes(source);
  const config = (await import('data:text/javascript,' + encodeURIComponent(js))).default;
  const routes = await config.headers?.() ?? [];
  const headers = Object.fromEntries((routes.find(r => r.source === '/:path*')?.headers ?? []).map(h=>[h.key,h.value]));
  console.log(revision, {poweredByHeader: config.poweredByHeader ?? 'default', headers});
  if (revision.startsWith('dd0cf59')) {
    assert.equal(config.poweredByHeader, false);
    assert.equal(headers['X-Content-Type-Options'], 'nosniff');
    assert.equal(headers['X-Frame-Options'], 'DENY');
    assert.match(headers['Content-Security-Policy'], /frame-ancestors 'none'/);
  }
}

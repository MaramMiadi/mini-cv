import http from 'k6/http';
import { check, sleep } from 'k6';
export const options = {
  vus: 3, duration: '30s',
  thresholds: { http_req_failed: ['rate<0.01'], http_req_duration: ['p(95)<500'], checks: ['rate>0.99'] },
};
export default function () {
  const r = http.get(__ENV.BASE_URL + '/api/projects', { timeout: '4s' });
  check(r, { 'projects available': res => res.status === 200 && Array.isArray(res.json()) });
  sleep(1);
}

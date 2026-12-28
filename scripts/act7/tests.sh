#!/usr/bin/env bash
set -euo pipefail
k(){ kubectl -n portfolio "$@"; }
sql(){ k exec deploy/db -- psql -U portfolio_user -d portfolio -At -v ON_ERROR_STOP=1 -c "$1"; }
sql 'CREATE TABLE IF NOT EXISTS lab_pvc (id text primary key);'
token=$(openssl rand -hex 8)
sql "INSERT INTO lab_pvc VALUES ('$token')"
before=$(k get pod -l app=db -o jsonpath='{.items[0].metadata.name}')
k delete pod "$before"
k rollout status deploy/db --timeout=180s
after=$(k get pod -l app=db -o jsonpath='{.items[0].metadata.name}')
[[ "$after" != "$before" && $(sql "SELECT id FROM lab_pvc WHERE id='$token'") == "$token" ]]
echo "PVC: $token retained from $before to $after"
k get pvc
sql "DELETE FROM lab_pvc WHERE id='$token'"
auth(){ echo "kubectl auth can-i $*"; k auth can-i "$@" --as=system:serviceaccount:portfolio:portfolio; }
auth get configmap/portfolio
for verb in 'list secrets' 'delete pods'; do
  if auth $verb; then exit 1; else test $? = 1; fi
done
if k run rejected --image=busybox:1.37 --dry-run=server 2>reports/pss.log; then exit 1; fi
grep -i 'violates PodSecurity' reports/pss.log
k get networkpolicy
ip=$(k get svc api -o jsonpath='{.spec.clusterIP}')
k exec deploy/frontend -- node -e "fetch('http://$ip:4000/api/health').then(r=>{if(!r.ok)process.exit(1);console.log('frontend to api:',r.status)})"
k apply -f k8s/tests/visitor.yaml
k wait pod/visitor --for=condition=Ready --timeout=120s
k exec visitor -- node -e "const c=require('net').connect(4000,'$ip');c.on('connect',()=>process.exit(1));c.on('error',e=>{console.log('visitor to API:',e.code);process.exit(['ECONNREFUSED','EHOSTUNREACH','EACCES','ETIMEDOUT','ENETUNREACH'].includes(e.code)?0:2)});c.setTimeout(4000,()=>{console.log('visitor to API timed out');c.destroy()})"
k delete pod visitor --wait=false
for attempt in {1..30}; do
  if k get hpa api | grep -Eq '[0-9]+%/70%'; then break; fi
  sleep 5
done
k get hpa | tee reports/hpa.log
grep -Eq '[0-9]+%/70%' reports/hpa.log

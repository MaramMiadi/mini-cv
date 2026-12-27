const fs = require('node:fs');
function compare(csv) {
  const [, ...rows] = csv.trim().split(/\r?\n/);
  const map = new Map();
  for(const line of rows) {
    const [name, stage, ...raw] = line.split(',');
    const key = name + '/' + stage;
    if(map.has(key) || raw.length !== 4 || raw.some(v=>!/^\d+$/.test(v))) throw Error('Invalid row: '+key);
    map.set(key, raw.map(Number));
  }
  const out = ['| Image | Indicateur | Avant | Après | Écart |','|---|---|---:|---:|---:|'];
  for(const name of ['frontend','api']){
    const a=map.get(name+'/before'), b=map.get(name+'/after');
    if(!a||!b) throw Error('Missing measurement: '+name);
    ['Taille (octets)','Build (s)','Vulnérabilités','HIGH + CRITICAL'].forEach((metric,i)=>{
      out.push('| '+[name,metric,a[i],b[i],b[i]-a[i]].join(' | ')+' |');
    });
  }
  return out.join('\n');
}
if(require.main===module)console.log(compare(fs.readFileSync(process.argv[2],'utf8')));
module.exports=compare;

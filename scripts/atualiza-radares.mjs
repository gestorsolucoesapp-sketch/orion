// Baixa todos os radares fixos do Brasil no OpenStreetMap e grava radares.json
// Formato: { fonte, gerado, r: [[lon, lat, velocidade_max_ou_0], ...] }
import fs from 'node:fs';

const consulta = `[out:json][timeout:300];
area["ISO3166-1"="BR"][admin_level=2]->.br;
(node["highway"="speed_camera"](area.br););
out body;`;
const servidores = [
  'https://overpass-api.de/api/interpreter',
  'https://maps.mail.ru/osm/tools/overpass/api/interpreter',
  'https://overpass-api.de/api/interpreter'
];

for (const url of servidores) {
  try {
    const r = await fetch(url, {
      method: 'POST',
      body: 'data=' + encodeURIComponent(consulta),
      headers: { 'Content-Type': 'application/x-www-form-urlencoded', 'User-Agent': 'Orion-familia/1.0 (github.com/gestorsolucoesapp-sketch/orion)' }
    });
    if (!r.ok) { console.log(url, r.status); continue; }
    const j = await r.json();
    const lista = j.elements.map(e => [+e.lon.toFixed(5), +e.lat.toFixed(5), parseInt(String(e.tags?.maxspeed || '').replace(/\D/g, '')) || 0]);
    // trava de segurança: não troca o arquivo se veio quase vazio
    const atual = fs.existsSync('radares.json') ? JSON.parse(fs.readFileSync('radares.json', 'utf8')).r.length : 0;
    if (lista.length < Math.max(1000, atual * 0.7)) { console.log('Resposta pequena demais (' + lista.length + '), mantendo o arquivo atual'); process.exit(0); }
    fs.writeFileSync('radares.json', JSON.stringify({ fonte: 'OpenStreetMap (ODbL)', gerado: new Date().toISOString(), r: lista }));
    console.log('Radares:', lista.length);
    process.exit(0);
  } catch (e) { console.log(url, 'falhou:', e.message); }
}
console.log('Nenhum servidor respondeu, mantendo o arquivo atual');

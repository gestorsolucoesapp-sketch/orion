# Orion — navegação da família

App web (PWA) estilo Waze: busca de endereço, rotas com voz em português, recálculo, avisos (radar, blitz, buraco…) e favoritos.

- Mapa: OpenFreeMap (OpenStreetMap)
- Busca: Photon + Nominatim
- Rotas e instruções em pt-BR: Valhalla (FOSSGIS)

Teste sem sair de casa: abra com `?sim=1` ou use o botão "Simular viagem".

## Família (estilo Life360) — v2
- Banco: Supabase, projeto `orion-familia` (sa-east-1), schema privado `orion`; o app só acessa por funções `public.orion_*` com o token do aparelho.
- Convite: código de 6 letras (vale 7 dias) ou link `?convite=CÓDIGO`.
- Membros no mapa, lugares com aviso de chegada/saída, bateria, SOS (segurar 2 s), trajeto do dia, avisos de trânsito compartilhados, pausar localização.
- Limite do app web: no iPhone a posição só é enviada com o app aberto.

## Radares fixos — v3
- `radares.json`: todos os radares fixos do Brasil no OpenStreetMap (~10 mil, ~86% com velocidade máxima).
- Atualizado todo dia 1 pela Action "Atualiza radares" (`scripts/atualiza-radares.mjs`).
- O app avisa com bipe + voz ao se aproximar (700 m na estrada, 400 m na cidade) e manda reduzir se estiver acima do limite.

## Tempo (estilo Windy) — v4
- Botão 🌦️: previsão do lugar (agora, aviso de chuva nas próximas 3 h, 24 horas, 7 dias) — Open-Meteo.
- Camadas: 🌧️ chuva ao vivo (radar RainViewer, últimas 2 h, animação), 🛰️ nuvens (NASA GIBS GOES-East GeoColor), 💨 vento animado (Open-Meteo, grade 7×7 da tela).

-- Orion — banco da família (Supabase/Postgres)
-- Rodar inteiro num projeto novo (SQL Editor). Depois rodar o backup de dados, se houver.
-- Tabelas ficam no schema privado "orion"; o app só acessa pelas funções public.orion_* com o token do aparelho.

create schema if not exists orion;
revoke all on schema orion from public, anon, authenticated;

create table orion.circulo (
  id uuid primary key default gen_random_uuid(),
  nome text not null,
  codigo text unique,
  codigo_expira timestamptz,
  criado_em timestamptz not null default now()
);

create table orion.membro (
  id uuid primary key default gen_random_uuid(),
  circulo_id uuid not null references orion.circulo(id) on delete cascade,
  nome text not null,
  cor text not null default '#1976ff',
  papel text not null default 'membro' check (papel in ('admin','membro')),
  token uuid not null unique default gen_random_uuid(),
  compartilhando boolean not null default true,
  lat double precision, lon double precision, precisao real, velocidade real, rumo real,
  bateria smallint, carregando boolean,
  posicao_em timestamptz,
  visto_em timestamptz,
  lugar_atual uuid,
  lugar_desde timestamptz,
  entrou_em timestamptz not null default now()
);
create index on orion.membro(circulo_id);

create table orion.lugar (
  id uuid primary key default gen_random_uuid(),
  circulo_id uuid not null references orion.circulo(id) on delete cascade,
  nome text not null, icone text not null default '📍',
  lat double precision not null, lon double precision not null,
  raio integer not null default 150 check (raio between 50 and 2000),
  criado_por uuid references orion.membro(id) on delete set null,
  criado_em timestamptz not null default now()
);
create index on orion.lugar(circulo_id);

create table orion.evento (
  id bigserial primary key,
  circulo_id uuid not null references orion.circulo(id) on delete cascade,
  membro_id uuid references orion.membro(id) on delete cascade,
  tipo text not null check (tipo in ('chegou','saiu','sos','entrou','saiu_circulo','bateria')),
  lugar_id uuid references orion.lugar(id) on delete set null,
  texto text not null,
  lat double precision, lon double precision,
  em timestamptz not null default now()
);
create index on orion.evento(circulo_id, id desc);

create table orion.historico (
  id bigserial primary key,
  membro_id uuid not null references orion.membro(id) on delete cascade,
  lat double precision not null, lon double precision not null,
  velocidade real,
  em timestamptz not null default now()
);
create index on orion.historico(membro_id, em desc);

create table orion.alerta (
  id bigserial primary key,
  circulo_id uuid not null references orion.circulo(id) on delete cascade,
  membro_id uuid references orion.membro(id) on delete set null,
  tipo text not null,
  lat double precision not null, lon double precision not null, rumo real,
  em timestamptz not null default now(),
  expira timestamptz
);
create index on orion.alerta(circulo_id);

alter table orion.circulo enable row level security;
alter table orion.membro enable row level security;
alter table orion.lugar enable row level security;
alter table orion.evento enable row level security;
alter table orion.historico enable row level security;
alter table orion.alerta enable row level security;

-- distância em metros
create or replace function orion.dist_m(lat1 double precision, lon1 double precision, lat2 double precision, lon2 double precision)
returns double precision language sql immutable set search_path = '' as $$
  select 2 * 6371000 * asin(sqrt(
    power(sin(radians(lat2 - lat1) / 2), 2) +
    cos(radians(lat1)) * cos(radians(lat2)) * power(sin(radians(lon2 - lon1) / 2), 2)))
$$;

create or replace function orion.novo_codigo() returns text language plpgsql set search_path = '' as $$
declare a text := 'ABCDEFGHJKMNPQRSTUVWXYZ23456789'; c text; i int;
begin
  loop
    c := '';
    for i in 1..6 loop c := c || substr(a, 1 + floor(random() * length(a))::int, 1); end loop;
    exit when not exists (select 1 from orion.circulo where codigo = c);
  end loop;
  return c;
end $$;

create or replace function orion.eu(p_token uuid) returns orion.membro language plpgsql security definer set search_path = '' as $$
declare m orion.membro;
begin
  select * into m from orion.membro where token = p_token;
  if not found then raise exception 'acesso_invalido' using errcode = '28000'; end if;
  return m;
end $$;

-- ================= funções usadas pelo app =================

-- criar família (quem cria vira admin)
create or replace function public.orion_criar_familia(p_familia text, p_nome text, p_cor text)
returns json language plpgsql security definer set search_path = '' as $$
declare c orion.circulo; m orion.membro;
begin
  if coalesce(trim(p_nome),'') = '' then raise exception 'nome_obrigatorio'; end if;
  insert into orion.circulo(nome, codigo, codigo_expira)
    values (coalesce(nullif(trim(p_familia),''),'Família'), orion.novo_codigo(), now() + interval '7 days') returning * into c;
  insert into orion.membro(circulo_id, nome, cor, papel) values (c.id, left(trim(p_nome),30), coalesce(p_cor,'#1976ff'), 'admin') returning * into m;
  insert into orion.evento(circulo_id, membro_id, tipo, texto) values (c.id, m.id, 'entrou', m.nome || ' criou a família');
  return json_build_object('token', m.token, 'membro_id', m.id);
end $$;

-- entrar com convite
create or replace function public.orion_entrar(p_codigo text, p_nome text, p_cor text)
returns json language plpgsql security definer set search_path = '' as $$
declare c orion.circulo; m orion.membro;
begin
  if coalesce(trim(p_nome),'') = '' then raise exception 'nome_obrigatorio'; end if;
  select * into c from orion.circulo where codigo = upper(trim(p_codigo));
  if not found or c.codigo_expira < now() then raise exception 'convite_invalido'; end if;
  if (select count(*) from orion.membro where circulo_id = c.id) >= 20 then raise exception 'familia_cheia'; end if;
  insert into orion.membro(circulo_id, nome, cor) values (c.id, left(trim(p_nome),30), coalesce(p_cor,'#16a34a')) returning * into m;
  insert into orion.evento(circulo_id, membro_id, tipo, texto) values (c.id, m.id, 'entrou', m.nome || ' entrou na família');
  return json_build_object('token', m.token, 'membro_id', m.id, 'familia', c.nome);
end $$;

-- ver convite antes de aceitar (nome da família)
create or replace function public.orion_ver_convite(p_codigo text)
returns json language plpgsql security definer set search_path = '' as $$
declare c orion.circulo;
begin
  select * into c from orion.circulo where codigo = upper(trim(p_codigo));
  if not found or c.codigo_expira < now() then return json_build_object('ok', false); end if;
  return json_build_object('ok', true, 'familia', c.nome,
    'membros', (select count(*) from orion.membro where circulo_id = c.id));
end $$;

-- estado completo para a tela
create or replace function public.orion_estado(p_token uuid, p_ultimo_evento bigint default 0)
returns json language plpgsql security definer set search_path = '' as $$
declare m orion.membro; c orion.circulo;
begin
  m := orion.eu(p_token);
  update orion.membro set visto_em = now() where id = m.id;
  select * into c from orion.circulo where id = m.circulo_id;
  if c.codigo_expira < now() then
    update orion.circulo set codigo = orion.novo_codigo(), codigo_expira = now() + interval '7 days' where id = c.id returning * into c;
  end if;
  return json_build_object(
    'eu', m.id, 'papel', m.papel, 'compartilhando', m.compartilhando,
    'familia', json_build_object('nome', c.nome, 'codigo', c.codigo, 'codigo_expira', c.codigo_expira),
    'membros', coalesce((select json_agg(json_build_object(
        'id', x.id, 'nome', x.nome, 'cor', x.cor, 'papel', x.papel, 'compartilhando', x.compartilhando,
        'lat', case when x.compartilhando then x.lat end, 'lon', case when x.compartilhando then x.lon end,
        'precisao', x.precisao, 'velocidade', x.velocidade, 'rumo', x.rumo,
        'bateria', x.bateria, 'carregando', x.carregando,
        'posicao_em', x.posicao_em, 'visto_em', x.visto_em,
        'lugar_atual', x.lugar_atual, 'lugar_desde', x.lugar_desde) order by x.entrou_em)
      from orion.membro x where x.circulo_id = c.id), '[]'::json),
    'lugares', coalesce((select json_agg(json_build_object('id', l.id, 'nome', l.nome, 'icone', l.icone, 'lat', l.lat, 'lon', l.lon, 'raio', l.raio) order by l.criado_em)
      from orion.lugar l where l.circulo_id = c.id), '[]'::json),
    'alertas', coalesce((select json_agg(json_build_object('id', a.id, 'tipo', a.tipo, 'lat', a.lat, 'lon', a.lon, 'rumo', a.rumo, 'em', a.em, 'membro_id', a.membro_id))
      from orion.alerta a where a.circulo_id = c.id and (a.expira is null or a.expira > now())), '[]'::json),
    'eventos', coalesce((select json_agg(e order by e.id desc) from (
        select ev.id, ev.membro_id, ev.tipo, ev.texto, ev.lat, ev.lon, ev.em from orion.evento ev
        where ev.circulo_id = c.id and ev.id > coalesce(p_ultimo_evento,0) and ev.em > now() - interval '3 days'
        order by ev.id desc limit 40) e), '[]'::json)
  );
end $$;

-- enviar posição (+ histórico, + chegada/saída dos lugares, + bateria fraca)
create or replace function public.orion_posicao(p_token uuid, p_lat double precision, p_lon double precision,
  p_precisao real default null, p_velocidade real default null, p_rumo real default null,
  p_bateria smallint default null, p_carregando boolean default null)
returns json language plpgsql security definer set search_path = '' as $$
declare m orion.membro; ult orion.historico; novo uuid; lg orion.lugar; ant orion.lugar;
begin
  m := orion.eu(p_token);
  if p_lat is null or p_lon is null or abs(p_lat) > 90 or abs(p_lon) > 180 then raise exception 'posicao_invalida'; end if;
  -- lugar atual com folga de saída (evita piscar na borda)
  if m.lugar_atual is not null then
    select * into ant from orion.lugar where id = m.lugar_atual;
    if found and orion.dist_m(p_lat, p_lon, ant.lat, ant.lon) <= ant.raio + 60 then novo := ant.id; end if;
  end if;
  if novo is null and coalesce(p_precisao, 0) < 150 then
    select l.id into novo from orion.lugar l where l.circulo_id = m.circulo_id
      and orion.dist_m(p_lat, p_lon, l.lat, l.lon) <= l.raio
      order by orion.dist_m(p_lat, p_lon, l.lat, l.lon) limit 1;
  end if;
  if coalesce(p_precisao, 0) >= 150 and novo is null and m.lugar_atual is not null then novo := m.lugar_atual; end if;

  if novo is distinct from m.lugar_atual then
    if m.lugar_atual is not null then
      select * into ant from orion.lugar where id = m.lugar_atual;
      if found then insert into orion.evento(circulo_id, membro_id, tipo, lugar_id, texto, lat, lon)
        values (m.circulo_id, m.id, 'saiu', ant.id, m.nome || ' saiu de ' || ant.nome, p_lat, p_lon); end if;
    end if;
    if novo is not null then
      select * into lg from orion.lugar where id = novo;
      insert into orion.evento(circulo_id, membro_id, tipo, lugar_id, texto, lat, lon)
        values (m.circulo_id, m.id, 'chegou', lg.id, m.nome || ' chegou em ' || lg.nome, p_lat, p_lon);
    end if;
  end if;

  if p_bateria is not null and p_bateria <= 15 and coalesce(m.bateria, 100) > 15 and not coalesce(p_carregando, false) then
    insert into orion.evento(circulo_id, membro_id, tipo, texto) values (m.circulo_id, m.id, 'bateria', m.nome || ' está com bateria fraca (' || p_bateria || '%)');
  end if;

  update orion.membro set lat = p_lat, lon = p_lon, precisao = p_precisao, velocidade = p_velocidade, rumo = p_rumo,
    bateria = coalesce(p_bateria, bateria), carregando = coalesce(p_carregando, carregando),
    posicao_em = now(), visto_em = now(),
    lugar_atual = novo, lugar_desde = case when novo is distinct from m.lugar_atual then now() else lugar_desde end
  where id = m.id;

  if m.compartilhando then
    select * into ult from orion.historico where membro_id = m.id order by em desc limit 1;
    if not found or now() - ult.em > interval '60 seconds' or orion.dist_m(p_lat, p_lon, ult.lat, ult.lon) > 40 then
      insert into orion.historico(membro_id, lat, lon, velocidade) values (m.id, p_lat, p_lon, p_velocidade);
    end if;
    if random() < 0.02 then delete from orion.historico where em < now() - interval '30 days'; end if;
  end if;
  return json_build_object('ok', true, 'lugar_atual', novo);
end $$;

create or replace function public.orion_lugar_salvar(p_token uuid, p_nome text, p_icone text, p_lat double precision, p_lon double precision, p_raio integer, p_id uuid default null)
returns json language plpgsql security definer set search_path = '' as $$
declare m orion.membro; l orion.lugar;
begin
  m := orion.eu(p_token);
  if coalesce(trim(p_nome),'') = '' then raise exception 'nome_obrigatorio'; end if;
  if p_id is null then
    insert into orion.lugar(circulo_id, nome, icone, lat, lon, raio, criado_por)
      values (m.circulo_id, left(trim(p_nome),40), coalesce(p_icone,'📍'), p_lat, p_lon, greatest(50, least(2000, coalesce(p_raio,150))), m.id) returning * into l;
  else
    update orion.lugar set nome = left(trim(p_nome),40), icone = coalesce(p_icone, icone), lat = p_lat, lon = p_lon,
      raio = greatest(50, least(2000, coalesce(p_raio,150))) where id = p_id and circulo_id = m.circulo_id returning * into l;
  end if;
  return json_build_object('id', l.id);
end $$;

create or replace function public.orion_lugar_apagar(p_token uuid, p_id uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare m orion.membro;
begin
  m := orion.eu(p_token);
  update orion.membro set lugar_atual = null where lugar_atual = p_id and circulo_id = m.circulo_id;
  delete from orion.lugar where id = p_id and circulo_id = m.circulo_id;
end $$;

create or replace function public.orion_sos(p_token uuid, p_lat double precision, p_lon double precision)
returns void language plpgsql security definer set search_path = '' as $$
declare m orion.membro;
begin
  m := orion.eu(p_token);
  insert into orion.evento(circulo_id, membro_id, tipo, texto, lat, lon) values (m.circulo_id, m.id, 'sos', '🆘 ' || m.nome || ' pediu ajuda!', p_lat, p_lon);
end $$;

create or replace function public.orion_alerta(p_token uuid, p_tipo text, p_lat double precision, p_lon double precision, p_rumo real, p_horas real)
returns json language plpgsql security definer set search_path = '' as $$
declare m orion.membro; a orion.alerta;
begin
  m := orion.eu(p_token);
  insert into orion.alerta(circulo_id, membro_id, tipo, lat, lon, rumo, expira)
    values (m.circulo_id, m.id, left(p_tipo,20), p_lat, p_lon, p_rumo, case when coalesce(p_horas,0) > 0 then now() + make_interval(secs => p_horas * 3600) end) returning * into a;
  return json_build_object('id', a.id);
end $$;

create or replace function public.orion_alerta_apagar(p_token uuid, p_id bigint)
returns void language plpgsql security definer set search_path = '' as $$
declare m orion.membro;
begin
  m := orion.eu(p_token);
  delete from orion.alerta where id = p_id and circulo_id = m.circulo_id;
end $$;

create or replace function public.orion_historico(p_token uuid, p_membro uuid, p_desde timestamptz)
returns json language plpgsql security definer set search_path = '' as $$
declare m orion.membro;
begin
  m := orion.eu(p_token);
  if not exists (select 1 from orion.membro where id = p_membro and circulo_id = m.circulo_id) then raise exception 'acesso_invalido'; end if;
  return coalesce((select json_agg(json_build_array(h.lon, h.lat, h.velocidade, h.em) order by h.em)
    from orion.historico h where h.membro_id = p_membro and h.em >= p_desde), '[]'::json);
end $$;

create or replace function public.orion_perfil(p_token uuid, p_nome text, p_cor text, p_compartilhando boolean)
returns void language plpgsql security definer set search_path = '' as $$
declare m orion.membro;
begin
  m := orion.eu(p_token);
  update orion.membro set nome = coalesce(nullif(left(trim(p_nome),30),''), nome), cor = coalesce(p_cor, cor),
    compartilhando = coalesce(p_compartilhando, compartilhando) where id = m.id;
end $$;

create or replace function public.orion_novo_convite(p_token uuid)
returns json language plpgsql security definer set search_path = '' as $$
declare m orion.membro; c orion.circulo;
begin
  m := orion.eu(p_token);
  update orion.circulo set codigo = orion.novo_codigo(), codigo_expira = now() + interval '7 days' where id = m.circulo_id returning * into c;
  return json_build_object('codigo', c.codigo, 'codigo_expira', c.codigo_expira);
end $$;

create or replace function public.orion_sair(p_token uuid, p_membro uuid default null)
returns void language plpgsql security definer set search_path = '' as $$
declare m orion.membro; alvo orion.membro;
begin
  m := orion.eu(p_token);
  if p_membro is null or p_membro = m.id then alvo := m;
  else
    if m.papel <> 'admin' then raise exception 'so_admin'; end if;
    select * into alvo from orion.membro where id = p_membro and circulo_id = m.circulo_id;
    if not found then return; end if;
  end if;
  insert into orion.evento(circulo_id, tipo, texto) values (alvo.circulo_id, 'saiu_circulo', alvo.nome || ' saiu da família');
  delete from orion.membro where id = alvo.id;
  -- se o admin saiu, passa para o mais antigo
  if alvo.papel = 'admin' and not exists (select 1 from orion.membro where circulo_id = alvo.circulo_id and papel = 'admin') then
    update orion.membro set papel = 'admin' where id = (select id from orion.membro where circulo_id = alvo.circulo_id order by entrou_em limit 1);
  end if;
end $$;

-- só estas funções ficam expostas ao app
revoke execute on all functions in schema public from public;
do $$ declare f text; begin
  for f in select p.oid::regprocedure::text from pg_proc p join pg_namespace n on n.oid = p.pronamespace
           where n.nspname = 'public' and p.proname like 'orion\_%' loop
    execute 'revoke execute on function ' || f || ' from public, authenticated';
    execute 'grant execute on function ' || f || ' to anon';
  end loop;
end $$;
revoke execute on all functions in schema orion from public, anon, authenticated;

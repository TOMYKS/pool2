import postgres from 'postgres'
import { randomBytes, createHash, scrypt, timingSafeEqual } from 'node:crypto'
import { promisify } from 'node:util'
import assert from 'node:assert/strict'

const sql = postgres(process.env.DATABASE_URL, {
  ssl: 'verify-full', max: 3, idle_timeout: 15, connect_timeout: 8,
  connection: {statement_timeout: 5000}, onnotice: () => {}
})

export async function initialize() {
  await sql`CREATE TABLE IF NOT EXISTS pool_users (
    id char(64) PRIMARY KEY, username varchar(18) NOT NULL UNIQUE,
    nickname varchar(18) NOT NULL, salt bytea NOT NULL, verifier bytea NOT NULL,
    session_hash char(64), expires timestamptz)`
  await sql`CREATE UNIQUE INDEX IF NOT EXISTS pool_sessions ON pool_users (session_hash)`
  await sql`CREATE TABLE IF NOT EXISTS pool_ratings (
    mode smallint CHECK (mode BETWEEN 0 AND 2),
    player char(64), nickname varchar(18) NOT NULL,
    elo integer NOT NULL DEFAULT 1000,
    PRIMARY KEY (mode, player))`
  await sql`CREATE INDEX IF NOT EXISTS pool_top ON pool_ratings (mode, elo DESC, player)`
  await sql`CREATE TABLE IF NOT EXISTS pool_match_history (
    match_id char(64) NOT NULL, player char(64) NOT NULL,
    mode smallint NOT NULL CHECK (mode BETWEEN 0 AND 2),
    opponent varchar(40) NOT NULL, won boolean NOT NULL,
    ranked boolean NOT NULL, elo_delta integer, ended_at timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY (match_id, player))`
  await sql`CREATE INDEX IF NOT EXISTS pool_history_player ON pool_match_history (player, ended_at DESC)`
  await sql`CREATE TABLE IF NOT EXISTS pool_devices (
    token_hash char(64) PRIMARY KEY, player char(64) REFERENCES pool_users(id) ON DELETE CASCADE,
    expires timestamptz NOT NULL)`
  await sql`INSERT INTO pool_devices SELECT session_hash,id,expires FROM pool_users
    WHERE expires > now() AND session_hash IS NOT NULL ON CONFLICT DO NOTHING`
  await sql`DELETE FROM pool_devices WHERE expires <= now()`
  // Identidades efímeras propias, antes de aceptar conexiones.
  const ids = []
  try {
    for (let i=0; i<2; i++) {
      const nombre = 'Test_' + random().slice(0,12)
      const clave = i === 0 ? "" : "x"
      const created = await account({nombre, clave, crear:true})
      assert.ok(created.token, 'registro')
      const user = await session(created)
      assert.ok(user.perfil, 'sesión')
      ids.push(user)
      const login = await account({nombre, clave, crear:false})
      assert.ok(login.token && (await session(login)).perfil === user.perfil, 'ingreso')
      assert.equal((await session(created)).perfil, user.perfil)
    }
    const match = {modo:0, gana:ids[0], pierde:ids[1], id:random()}
    const [points, replay] = await Promise.all([result(match), result(match)])
    assert.deepEqual(points, replay)
    assert.equal(points.delta,16)
    assert.equal((await ranking({modo:0, perfil:ids[0].perfil})).elo,1016)
    assert.equal((await ranking({modo:1, perfil:ids[0].perfil})).elo,1000)
    assert.equal((await history({perfil:ids[0].perfil, modo:0})).victorias, 1)
    await result({modo:1, gana:{...ids[1], cuenta:true}, pierde:{...ids[0], cuenta:true}, competitivo:false})
    assert.equal((await history({perfil:ids[0].perfil, modo:-1})).derrotas, 1)
    assert.equal((await history({perfil:ids[0].perfil, modo:2})).partidas, 0)
    const {grupos} = await history({perfil:ids[0].perfil,todos:true})
    assert.deepEqual(grupos.map(g=>g.partidas),[2,1,1,0])
    console.log('Registro, sesión y Elo verificados')
  } finally {
    for (const {perfil} of ids) {
      await sql`DELETE FROM pool_match_history WHERE player = ${perfil}`
      await sql`DELETE FROM pool_ratings WHERE player = ${perfil}`
      await sql`DELETE FROM pool_users WHERE id = ${perfil}`
    }
  }
}

const hash = value => createHash('sha256').update(value).digest('hex')
const random = () => randomBytes(32).toString('hex')
const derive = promisify(scrypt)
const attempts = new Map()
let busy = 0
export async function account({nombre, clave, crear}) {
  if (typeof nombre !== 'string' || !/^[A-Za-z0-9_]{3,18}$/.test(nombre))
    return {error:'Usá de 3 a 18 letras sin tildes, números o guion bajo.'}
  if (typeof clave !== 'string' || [...clave].length > 96)
    return {error:'Ingresá una contraseña de hasta 96 caracteres.'}
  const name = nombre.toLowerCase()
  const now = Date.now()
  for (const [k, value] of attempts) if (value.until < now) attempts.delete(k)
  const limit = attempts.get(name) || {n:0, until:now+60000}
  if (limit.n >= 5 || attempts.size >= 150 || busy >= 2)
    return {error:'Hay muchos intentos. Probá de nuevo en un minuto.'}
  limit.n++
  attempts.set(name, limit)
  busy++
  try {
    const [user] = await sql`SELECT salt, verifier, nickname FROM pool_users WHERE username = ${name}`
    const salt = user?.salt ?? randomBytes(16)
    const key = await derive(clave, salt, 32, {N:32768, r:8, p:3, maxmem:64*1024*1024})
    const token = random()
    if (crear === true) {
      const rows = await sql`INSERT INTO pool_users
        (id, username, nickname, salt, verifier, session_hash, expires)
        VALUES (${random()}, ${name}, ${nombre}, ${salt}, ${key}, ${hash(token)}, now()+interval '30 days')
        ON CONFLICT (username) DO NOTHING RETURNING id`
      if (!rows.length) return {error:'Ese usuario ya existe. Elegí otro o iniciá sesión.'}
    } else {
      if (!user || !timingSafeEqual(user.verifier, key))
        return {error:'Usuario o contraseña incorrectos.'}
      await sql`UPDATE pool_users SET session_hash = ${hash(token)}, expires = now()+interval '30 days'
        WHERE username = ${name}`
    }
    await sql`INSERT INTO pool_devices SELECT ${hash(token)},id,now()+interval '90 days'
      FROM pool_users WHERE username = ${name} ON CONFLICT DO NOTHING`
    attempts.delete(name)
    return {token, nombre:user?.nickname ?? nombre}
  } finally {
    busy--
  }
}

export async function session({token}) {
  const [user] = await sql`SELECT u.id AS perfil, u.nickname AS nombre,
    d.expires < now()+interval '80 days' AS renovar FROM pool_devices d JOIN pool_users u ON u.id=d.player
    WHERE d.token_hash = ${hash(token)} AND d.expires > now()`
  if (user?.renovar) await sql`UPDATE pool_devices SET expires=now()+interval '90 days'
    WHERE token_hash=${hash(token)}`
  return user ?? {error:'Sesión vencida. Volvé a iniciar sesión.'}
}

export async function ranking({modo, perfil}) {
  const rows = await sql`
    WITH ranked AS (
      SELECT nickname AS nombre, elo, player = ${perfil} AS yo,
        row_number() OVER (ORDER BY elo DESC, player)::int AS puesto
      FROM pool_ratings WHERE mode = ${modo}
    ) SELECT * FROM ranked WHERE puesto <= 10 OR yo ORDER BY puesto`
  const me = rows.find(row => row.yo)
  return {lista: rows.slice(0,10), elo: me?.elo ?? 1000, puesto: me?.puesto ?? 0}
}

// Serializar por jugador evita perder puntos si se solapan dos despliegues.
export async function history({perfil, modo, todos}) {
  if (todos) {
    const rows = await sql`SELECT * FROM (
      SELECT mode AS modo, opponent AS rival, won AS victoria, ranked AS competitiva,
      elo_delta AS delta, ended_at AS fecha, row_number() OVER
      (PARTITION BY mode ORDER BY ended_at DESC, match_id)::int AS fila,
      count(*) OVER (PARTITION BY mode)::int AS partidas,
      count(*) FILTER (WHERE won) OVER (PARTITION BY mode)::int AS victorias
      FROM pool_match_history WHERE player=${perfil}
    ) h WHERE fila<=20 ORDER BY fecha DESC, fila`
    const grupos = Array.from({length:4},()=>({partidas:0,victorias:0,derrotas:0,lista:[]}))
    for (const {fila,partidas,victorias,...row} of rows) {
      const grupo = grupos[row.modo+1]
      if (fila===1) {
        for (const g of [grupos[0],grupo]) {
          g.partidas+=partidas
          g.victorias+=victorias
          g.derrotas+=partidas-victorias
        }
      }
      grupo.lista.push(row)
      if (grupos[0].lista.length<20) grupos[0].lista.push(row)
    }
    return {grupos}
  }
  const [stats] = await sql`SELECT count(*)::int AS partidas,
    count(*) FILTER (WHERE won)::int AS victorias,
    count(*) FILTER (WHERE NOT won)::int AS derrotas
    FROM pool_match_history WHERE player = ${perfil} AND (${modo}::int = -1 OR mode = ${modo}::int)`
  const lista = await sql`SELECT mode AS modo, opponent AS rival, won AS victoria,
    ranked AS competitiva, elo_delta AS delta, ended_at AS fecha
    FROM pool_match_history WHERE player = ${perfil} AND (${modo}::int = -1 OR mode = ${modo}::int)
    ORDER BY ended_at DESC LIMIT 20`
  return {...stats, lista}
}

export async function result({modo, gana, pierde, competitivo = true, id = random()}) {
  if (gana.perfil === pierde.perfil) throw Error()
  return sql.begin(async tx => {
    let delta = 0, ganador = 0, perdedor = 0
    if (competitivo) {
      const players = [gana, pierde].sort((a,b) => a.perfil.localeCompare(b.perfil))
      for (const {perfil, nombre} of players) {
        await tx`INSERT INTO pool_ratings (mode, player, nickname)
          VALUES (${modo}, ${perfil}, ${nombre})
          ON CONFLICT (mode, player) DO UPDATE SET nickname = EXCLUDED.nickname`
      }
      const rows = await tx`SELECT player, elo FROM pool_ratings
        WHERE mode = ${modo} AND player IN (${gana.perfil}, ${pierde.perfil}) FOR UPDATE`
      const elo = player => rows.find(row => row.player === player.perfil).elo
      // Los dos jugadores ya están bloqueados por la transacción.
      const [previous] = await tx`SELECT elo_delta FROM pool_match_history
        WHERE match_id = ${id} AND player = ${gana.perfil}`
      if (previous) return {delta:previous.elo_delta, ganador:elo(gana), perdedor:elo(pierde)}
      delta = Math.max(1, Math.round(32 / (1 + 10 ** ((elo(gana) - elo(pierde)) / 400))))
      ganador = elo(gana) + delta
      perdedor = elo(pierde) - delta
      await tx`UPDATE pool_ratings SET elo = elo +
        CASE WHEN player = ${gana.perfil} THEN ${delta}::integer ELSE ${-delta}::integer END
        WHERE mode = ${modo} AND player IN (${gana.perfil}, ${pierde.perfil})`
    }
    for (const [player, opponent, won] of [[gana,pierde,true], [pierde,gana,false]]) {
      if (!competitivo && player.cuenta !== true) continue
      await tx`INSERT INTO pool_match_history (match_id, player, mode, opponent, won, ranked, elo_delta)
        VALUES (${id}, ${player.perfil}, ${modo}, ${opponent.nombre}, ${won}, ${competitivo},
          ${competitivo ? (won ? delta : -delta) : null})
        ON CONFLICT (match_id, player) DO NOTHING`
    }
    return {delta, ganador, perdedor}
  })
}

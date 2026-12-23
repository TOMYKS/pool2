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
  // Identidades efímeras propias, antes de aceptar conexiones.
  const ids = []
  try {
    for (let i=0; i<2; i++) {
      const nombre = 'Test_' + random().slice(0,12)
      const clave = random()
      const created = await account({nombre, clave, crear:true})
      assert.ok(created.token, 'registro')
      const user = await session(created)
      assert.ok(user.perfil, 'sesión')
      ids.push(user)
      const login = await account({nombre, clave, crear:false})
      assert.ok(login.token && (await session(login)).perfil === user.perfil, 'ingreso')
    }
    const points = await result({modo:0, gana:ids[0], pierde:ids[1]})
    assert.equal(points.delta,16)
    assert.equal((await ranking({modo:0, perfil:ids[0].perfil})).elo,1016)
    assert.equal((await ranking({modo:1, perfil:ids[0].perfil})).elo,1000)
    console.log('Registro, sesión y Elo verificados')
  } finally {
    for (const {perfil} of ids) {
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
  if (typeof clave !== 'string' || !clave.length || [...clave].length > 96)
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
        VALUES (${random()}, ${name}, ${nombre}, ${salt}, ${key}, ${hash(token)}, now()+interval '12 hours')
        ON CONFLICT (username) DO NOTHING RETURNING id`
      if (!rows.length) return {error:'Ese usuario ya existe. Elegí otro o iniciá sesión.'}
    } else {
      if (!user || !timingSafeEqual(user.verifier, key))
        return {error:'Usuario o contraseña incorrectos.'}
      await sql`UPDATE pool_users SET session_hash = ${hash(token)}, expires = now()+interval '12 hours'
        WHERE username = ${name}`
    }
    attempts.delete(name)
    return {token, nombre:user?.nickname ?? nombre}
  } finally {
    busy--
  }
}

export async function session({token}) {
  const [user] = await sql`SELECT id AS perfil, nickname AS nombre FROM pool_users
    WHERE session_hash = ${hash(token)} AND expires > now()`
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
export async function result({modo, gana, pierde}) {
  if (gana.perfil === pierde.perfil) throw Error()
  return sql.begin(async tx => {
    const players = [gana, pierde].sort((a,b) => a.perfil.localeCompare(b.perfil))
    for (const {perfil, nombre} of players) {
      await tx`INSERT INTO pool_ratings (mode, player, nickname)
        VALUES (${modo}, ${perfil}, ${nombre})
        ON CONFLICT (mode, player) DO UPDATE SET nickname = EXCLUDED.nickname`
    }
    const rows = await tx`SELECT player, elo FROM pool_ratings
      WHERE mode = ${modo} AND player IN (${gana.perfil}, ${pierde.perfil}) FOR UPDATE`
    const elo = player => rows.find(row => row.player === player.perfil).elo
    const delta = Math.max(1, Math.round(32 / (1 + 10 ** ((elo(gana) - elo(pierde)) / 400))))
    await tx`UPDATE pool_ratings SET elo = elo +
      CASE WHEN player = ${gana.perfil} THEN ${delta}::integer ELSE ${-delta}::integer END
      WHERE mode = ${modo} AND player IN (${gana.perfil}, ${pierde.perfil})`
    return {delta, ganador: elo(gana) + delta, perdedor: elo(pierde) - delta}
  })
}

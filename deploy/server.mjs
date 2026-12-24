// Un único proceso de Godot simula las mesas. Render termina TLS en el puerto público.
import http from 'node:http'
import net from 'node:net'
import { spawn } from 'node:child_process'
import { once } from 'node:events'
import { check } from './check.mjs'

const local = '127.0.0.1'
const port = Number(process.env.PORT || 10000)
const enginePort = 19081
const panel = process.argv.find(arg => /^--control=\d+$/.test(arg))
const dev = process.argv.includes('--local') && !process.env.RENDER
let ready = false
let verified = false
let database
if (!dev) {
  if (!process.env.DATABASE_URL) throw Error('Falta DATABASE_URL')
  database = await import('./ratings.mjs')
  try {
    await database.initialize()
  } catch (error) {
    console.error('Postgres no está listo:', error.code || error.name)
    process.exit(1)
  }
  console.log('Postgres conectado')
}

// Las solicitudes de puntaje viajan fuera del WebSocket y nunca se exponen a Internet.
const internal = http.createServer(async (req, res) => {
  if (req.method !== 'POST') return res.writeHead(404).end()
  try {
    const methods = new Map([['/ranking',database.ranking],['/resultado',database.result],
      ['/cuenta',database.account],['/sesion',database.session],['/historial',database.history]])
    if (!methods.has(req.url)) throw Error()
    let body = ''
    req.setEncoding('utf8')
    for await (const chunk of req) {
      body += chunk
      if (body.length > 4096) throw Error()
    }
    const data = JSON.parse(body)
    const result = await methods.get(req.url)(data)
    res.writeHead(200, {'Content-Type':'application/json'}).end(JSON.stringify(result))
  } catch {
    console.error('No se pudo procesar la consulta de Elo')
    res.writeHead(503).end()
  }
})
if (!dev) {
  internal.listen(0, local)
  await once(internal, 'listening')
}
const args = ['--headless', '--audio-driver', 'Dummy', '--script', 'res://online/servidor.gd',
  '--', '--ip=' + local, '--puerto=' + enginePort]
if (!dev) args.push('--api=' + internal.address().port)
else args.push('--datos=res://.godot/local-' + process.pid + '.cfg')
if (panel) args.push('--panel', panel)
const env = {...process.env}
delete env.DATABASE_URL
const engine = spawn(process.env.GODOT_BIN || 'godot', args, {env, stdio:['ignore','pipe','inherit']})
engine.stdout.on('data', data => {
  process.stdout.write(data)
  if (!ready && data.toString().includes('Simply Pool en ')) {
    ready = true
    if (!dev && !panel) check('ws://127.0.0.1:' + port).then(() => {
      verified = true
      console.log('Mesa privada verificada con dos clientes')
      if (process.env.RENDER_EXTERNAL_HOSTNAME) setTimeout(async () => {
        try {
          await check('wss://' + process.env.RENDER_EXTERNAL_HOSTNAME)
          console.log('Partida WSS pública verificada')
        } catch (e) {
          console.error('No se pudo confirmar WSS público:', e.name)
        }
      }, 45000)
    }).catch(e => console.error('Falló la prueba de mesa privada:', e.name))
  }
})
engine.once('exit', code => process.exit(code ?? 1))
process.on('SIGTERM', () => engine.kill())
process.on('SIGINT', () => engine.kill())

const server = http.createServer({headersTimeout:10000}, (req, res) => {
  if (req.url !== '/' && req.url !== '/health') return res.writeHead(404).end()
  res.writeHead(ready ? 200 : 503, {'Content-Type':'application/json', 'Cache-Control':'no-store'})
  res.end(JSON.stringify({game:'Simply Pool', ready, persistent:!dev, verified}))
})
server.maxConnections = 80
server.on('upgrade', (req, socket, head) => {
  const key = req.headers['sec-websocket-key']
  if (!ready || req.url !== '/' || req.method !== 'GET' ||
      req.headers.upgrade?.toLowerCase() !== 'websocket' ||
      req.headers['sec-websocket-version'] !== '13' || !/^[a-zA-Z0-9+/]{22}==$/.test(key)) {
    return socket.destroy()
  }
  const target = net.connect(enginePort, local)
  for (const [a,b] of [[socket,target],[target,socket]]) {
    a.on('error', () => a.destroy())
    a.on('close', () => b.destroy())
    a.setNoDelay(true)
    a.setTimeout(25000, () => a.destroy())
  }
  target.write(['GET / HTTP/1.1','Host: localhost','Connection: Upgrade','Upgrade: websocket',
    'Sec-WebSocket-Key: ' + key,'Sec-WebSocket-Version: 13','',''].join('\r\n'))
  if (head.length) target.write(head)
  socket.pipe(target).pipe(socket)
})
server.listen(port, dev || panel ? local : '0.0.0.0', () => console.log('HTTP listening:', port))

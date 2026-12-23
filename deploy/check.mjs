import { randomBytes } from 'node:crypto'
import assert from 'node:assert/strict'
import { once } from 'node:events'

// No se crean usuarios ni partidas públicas. La sonda abre una mesa privada.
export async function check(url) {
  const a = new WebSocket(url)
  const b = new WebSocket(url)
  const send = (client, data) => client.send(JSON.stringify(data))
  function expect(client, operation) {
    return new Promise((resolve,reject) => {
      const timer = setTimeout(() => reject(Error('Tiempo agotado: ' + operation)), 14000)
      client.onmessage = async ({data}) => {
        const packet = Buffer.from(await data.arrayBuffer())
        clearTimeout(timer)
        if (!packet.includes(Buffer.from(operation))) reject(Error('Respuesta inesperada: ' + operation))
        else resolve(packet)
      }
    })
  }
  try {
    await Promise.all([a,b].map(async client => {
      await once(client, 'open', {signal:AbortSignal.timeout(15000)})
      send(client, {op:'hola', nombre:'Test', token:randomBytes(32).toString('hex')})
      await expect(client, 'listo')
    }))
    send(a, {op:'crear', modo:0})
    const sala = await expect(a, 'codigo')
    const codigo = sala.toString('latin1').match(/[A-F0-9]{6}/)?.[0]
    assert.ok(codigo)
    send(b, {op:'unir', codigo})
    await Promise.all([expect(a,'inicio'),expect(b,'inicio')])
  } finally {
    a.close()
    b.close()
  }
}

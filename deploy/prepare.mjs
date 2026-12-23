// Ejecutar solamente sobre una copia para el servidor, antes de la importación.
import { readFileSync, writeFileSync, globSync } from 'node:fs'
if (process.env.POOL_BUILD !== 'server') throw Error('Se requiere una copia de compilación')
function edit(path, transform) {
  const source = readFileSync(path, 'utf8')
  const result = transform(source)
  if (result === source) throw Error('Revisar plantilla: ' + path)
  writeFileSync(path, result)
}
for (const path of globSync('assets/**/*.png.import')) {
  const data = readFileSync(path,'utf8')
  writeFileSync(path, data.replace(/process\/size_limit=\d+/, 'process/size_limit=32'))
}
// El árbitro no necesita cargar el bar ni la cartelería para calcular un tiro.
edit('scenes/sala.tscn', s => s
  .replace(/^\[ext_resource .*id="(?:29_p1vf7|30_ts382|31_t602c|32_chl3r|33_cartel_neon)"\].*$/gm,'')
  .replace(/\[node name="Ambiente"[^]*?(?=\[node name="Mesa")/, '[node name="Ambiente" type="Node" parent="."]\n')
  .replace(/\[node name="Cartel Neon"[^]*?(?=\[connection )/, '[node name="Cartel Neon" type="Node" parent="."]\n')
  .replace('[editable path="Cartel Neon"]',''))
edit('project.godot', s => s.replace('[physics]', `[physics]

jolt_physics_3d/limits/temporary_memory_buffer_size=8
jolt_physics_3d/limits/max_bodies=1024
jolt_physics_3d/limits/max_body_pairs=4096
jolt_physics_3d/limits/max_contact_constraints=2048`))

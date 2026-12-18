import {readFile,readdir} from 'node:fs/promises'
import {createHash} from 'node:crypto'
import assert from 'node:assert/strict'
const manifest=await readFile('CHECKSUMS_SHA256.txt','utf8')
let count=0
for(const line of manifest.trim().split('\n')){
 const match=line.match(/^([a-f0-9]{64})  (.+)$/);assert.ok(match,'Malformed checksum line')
 const [_,hash,path]=match;assert.ok(!path.startsWith('/')&&!path.split('/').includes('..'),'Unsafe checksum path')
 assert.ok(!/^(node_modules|\.next)\//.test(path),'Generated dependency/build file included')
 assert.ok(!/^\.env($|\.)/.test(path)||['.env.example','.env.e2e.example'].includes(path),'Secret environment file included')
 assert.equal(createHash('sha256').update(await readFile(path)).digest('hex'),hash,`Checksum mismatch: ${path}`);count++
}
const pkg=JSON.parse(await readFile('package.json','utf8')),lock=JSON.parse(await readFile('package-lock.json','utf8'))
assert.equal(pkg.version,lock.packages[''].version)
assert.deepEqual(pkg.dependencies,lock.packages[''].dependencies)
assert.deepEqual(pkg.devDependencies,lock.packages[''].devDependencies)
for(const name of await readdir('supabase/migrations'))assert.ok(manifest.includes(`supabase/migrations/${name}`))
console.log(`${count} source/evidence files verified; lockfile and migration inventory consistent`)

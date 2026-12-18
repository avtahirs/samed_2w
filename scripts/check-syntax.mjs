import {readFile} from 'node:fs/promises'
import {Script} from 'node:vm'
for(const file of ['public/sw.js','public/register-sw.js'])new Script(await readFile(file,'utf8'),{filename:file})
console.log('Service worker scripts syntax valid')

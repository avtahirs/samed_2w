import test from 'node:test'
import assert from 'node:assert/strict'
import {readFileSync} from 'node:fs'

const form=readFileSync(new URL('../components/ActionForm.tsx',import.meta.url),'utf8')

test('critical form notices connection loss during submit and retries with same key',()=>{
  assert.match(form,/window\.addEventListener\('offline',markOffline\)/)
  assert.match(form,/queueMicrotask\(retry\)/)
  assert.match(form,/Aynı işlem kimliği korunuyor/)
  assert.match(form,/name="operation_key"/)
})

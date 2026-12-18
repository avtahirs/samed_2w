import { z } from 'zod'
export type DeviceScanResult = {
  brand?: string
  model?: string
  serial_number?: string
  error_code?: string
  category?: string
  confidence?: number
  notes?: string
}

export async function scanDeviceImage(dataUrl: string): Promise<DeviceScanResult> {
  if (process.env.FEATURE_AI_OCR !== 'true') throw new Error('AI/OCR özelliği kapalı')
  const key = process.env.OPENAI_API_KEY
  if (!key) throw new Error('OPENAI_API_KEY tanımlı değil')
  const model = process.env.OPENAI_VISION_MODEL
  if (!model) throw new Error('OPENAI_VISION_MODEL tanımlı değil')
  const response = await fetch('https://api.openai.com/v1/responses', {
    method: 'POST',
    signal: AbortSignal.timeout(20000),
    headers: { Authorization: `Bearer ${key}`, 'Content-Type': 'application/json' },
    body: JSON.stringify({
      model,
      store: false,
      input: [{ role: 'user', content: [
        { type: 'input_text', text: 'Endüstriyel elektronik cihaz etiketini/panelini oku. Yalnız JSON döndür: {"brand":"","model":"","serial_number":"","error_code":"","category":"PLC|HMI|Servo Drive|VFD/Inverter|Power Supply|Other","confidence":0-1,"notes":""}. Görülmeyen alanı boş bırak. Kesin arıza teşhisi verme.' },
        { type: 'input_image', image_url: dataUrl, detail: 'low' }
      ] }],
      max_output_tokens: 500
    })
  })
  if (!response.ok) throw new Error(`AI servisi hata verdi (${response.status})`)
  const json: any = await response.json()
  const text = json.output_text || json.output?.flatMap((x:any)=>x.content||[]).find((x:any)=>x.type==='output_text')?.text || ''
  const cleaned = String(text).replace(/^```json\s*/i,'').replace(/```$/,'').trim()
  const schema=z.object({brand:z.string().max(100).optional(),model:z.string().max(150).optional(),serial_number:z.string().max(150).optional(),error_code:z.string().max(100).optional(),category:z.string().max(100).optional(),confidence:z.number().min(0).max(1).optional(),notes:z.string().max(2000).optional()})
  try { return schema.parse(JSON.parse(cleaned)) } catch { return { notes:'AI çıktısı yapılandırılamadı; manuel giriş kullanın.' } }
}

import { ZodError } from 'zod'
export type ActionResult = { error?: string; success?: boolean; generatedSecret?: string }
const messages: Record<string,string> = {
  'approved provider document required':'Servisi doğrulamak için önce geçerli bir belgeyi onaylayın.',
  'invalid transition':'Bu aşamaya geçilemiyor. Sayfayı yenileyin.',
  'price changed; refresh before approving':'Kesin bedel güncellenmiş. Sayfayı yenileyerek yeniden inceleyin.',
  'latest passing or customer-approved conditional test required':'Son test başarılı olmalı; şartlı test için müşteri onayı gerekli.',
  'approval and work record required':'Müşteri onayı ve yapılan işlem kaydı gerekli.',
  'quote cannot be accepted':'Bu teklif artık kabul edilemiyor. Sayfayı yenileyin.',
  'membership already exists':'Firma kurulumu zaten tamamlanmış.',
  'gross must equal approved final price':'Brüt bedel, müşterinin onayladığı kesin bedele eşit olmalı.',
  'resolution required':'Vaka kapanışı için en az 10 karakter çözüm notu yazın.',
  'warranty is not active':'Garanti süresi dolmuş veya açık bir garanti talebi var.',
  'preview zero amount Credit grant already used for this company':'Şirket için tanıtım dönemi ücretsiz Credit yüklemesi daha önce kullanılmış.',
  'preview zero amount Credit grant already used for this user':'Kişisel cüzdan için tanıtım dönemi ücretsiz Credit yüklemesi daha önce kullanılmış.',
  'company billing permission required':'Şirket adına Credit işlemi için faturalama yönetimi yetkisi gerekir.',
  'billing.manage permission required':'Şirket fatura bilgilerini düzenlemek için faturalama yönetimi yetkisi gerekir.'
}
export async function runAction(work:()=>Promise<void|Partial<ActionResult>>): Promise<ActionResult> {
  try { const extra=await work(); return {success:true,...(extra||{})} } catch(e:unknown) {
    if (typeof e==='object' && e && 'digest' in e && typeof e.digest==='string' && e.digest.startsWith('NEXT_REDIRECT')) throw e
    if (e instanceof ZodError) return {error:'Alanları kontrol edin: değerler eksik, sınır dışında veya geçersiz.'}
    const message = typeof e==='object' && e && 'message' in e ? String(e.message) : ''
    if (messages[message]) return {error:messages[message]}
    if (e instanceof Error && /^(Dosya|Belge|Servis profili)/.test(message)) return {error:message}
    console.error('WEONDU Servis action failed', {code:typeof e==='object' && e && 'code' in e ? e.code : 'operation_failed'})
    return {error:'İşlem kaydedilemedi. Yetkinizi ve mevcut iş aşamasını kontrol edin; sayfayı yenileyip tekrar deneyin.'}
  }
}

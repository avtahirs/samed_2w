import {getLocale} from '@/lib/i18n-server'

export default async function TransactionDisputePolicy(){
  const locale=await getLocale()
  return <main className="wrap">
    <article className="card">
      <h1>{locale==='en'?'Post-Transaction Dispute and Resolution Policy':'İşlem Sonrası Uyuşmazlık ve Çözüm Politikası'}</h1>
      <p>{locale==='en'
        ?'WEONDU enables the tracking of records, evidence, delivery, payment, quality and compliance data in transactions conducted by the parties through the platform. In a dispute, the parties’ statements, transaction-room records, uploaded documents, approval history and, where available, independent expert opinions are considered together.'
        :'WEONDU, tarafların platform üzerinden yürüttüğü işlemlerde kayıt, kanıt, teslim, ödeme, kalite ve uygunluk verilerinin izlenmesini sağlar. Uyuşmazlık halinde tarafların beyanları, işlem odası kayıtları, yüklenen belgeler, onay geçmişi ve varsa bağımsız uzman görüşleri birlikte değerlendirilir.'}</p>
      <p>{locale==='en'
        ?'WEONDU does not make a definitive finding of fact on behalf of either party without sufficient technical or legal basis. A resolution may include re-performance, price adjustment, refund, additional delivery, independent review or another method agreed by the parties.'
        :'WEONDU, yeterli teknik veya hukuki dayanak olmadan taraflardan biri adına kesin maddi vakıa kararı vermez. Çözüm; yeniden ifa, bedel düzeltmesi, iade, ek teslim, bağımsız inceleme veya tarafların mutabık kaldığı başka bir yöntem olabilir.'}</p>
    </article>
  </main>
}

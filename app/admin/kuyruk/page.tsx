import RoleNav from '@/components/RoleNav'
import ActionForm from '@/components/ActionForm'
import {requirePlatformAdmin} from '@/lib/platform-admin'
import {adminRetrySystemJob,adminCancelSystemJob} from '@/app/actions/queue'
import {fmtDate} from '@/lib/utils'

const statusLabel:Record<string,string>={
  queued:'Bekliyor',
  processing:'İşleniyor',
  retry:'Yeniden Denenecek',
  completed:'Tamamlandı',
  manual_review:'Manuel İnceleme',
  cancelled:'İptal'
}

function age(seconds:number){
  if(seconds<60)return seconds+' sn'
  if(seconds<3600)return Math.floor(seconds/60)+' dk'
  if(seconds<86400)return Math.floor(seconds/3600)+' sa'
  return Math.floor(seconds/86400)+' gün'
}

export default async function QueueAdminPage(){
  const {supabase,can}=await requirePlatformAdmin('queue.view')
  const canManage=can('queue.manage')
  const [{data:snapshotRows},{data:jobs},{data:heartbeat},{data:typeMetrics}]=await Promise.all([
    supabase.rpc('admin_queue_snapshot'),
    supabase.from('system_job_registry').select('*').order('created_at',{ascending:false}).limit(250),
    supabase.from('system_queue_heartbeat').select('*').eq('id',1).maybeSingle(),
    supabase.rpc('admin_queue_type_metrics')
  ])
  const s=(snapshotRows as any[])?.[0]||{}
  const heartbeatAge=heartbeat?.last_completed_at
    ?Math.max(0,Math.floor((Date.now()-new Date(heartbeat.last_completed_at).getTime())/1000))
    :null

  return <main className="wrap admin-command-center">
    <RoleNav role="admin"/>

    <section className="platform-hero">
      <div>
        <span className="platform-kicker">WEONDU ADMIN · SİSTEM KUYRUĞU</span>
        <h1>Bekleyen işler kaybolmadan devam etsin.</h1>
        <p>Arka plan işleri kalıcı PostgreSQL kuyruğunda tutulur. Geçici hata alan işler otomatik yeniden denenir; üst sınırı aşanlar manuel incelemeye ayrılır.</p>
      </div>
      <div className="hero-mini-stats">
        <span><b>{s.queued||0}</b> Bekleyen</span>
        <span><b>{s.retrying||0}</b> Yeniden Denenecek</span>
        <span><b>{s.manual_review||0}</b> Manuel İnceleme</span>
      </div>
    </section>

    <section className="admin-report-period-grid">
      <article className="card admin-report-period">
        <div className="section-heading"><span>CANLI DURUM</span><h2>Kuyruk Sağlığı</h2></div>
        <div className="admin-report-kpis">
          <div><span>Bekliyor</span><b>{s.queued||0}</b></div>
          <div><span>İşleniyor</span><b>{s.processing||0}</b></div>
          <div><span>Retry</span><b>{s.retrying||0}</b></div>
          <div><span>Manuel</span><b>{s.manual_review||0}</b></div>
        </div>
      </article>
      <article className="card admin-report-period">
        <div className="section-heading"><span>SON 24 SAAT</span><h2>İşlem Sonuçları</h2></div>
        <div className="admin-report-kpis">
          <div><span>Tamamlandı</span><b>{s.completed_24h||0}</b></div>
          <div><span>İptal</span><b>{s.cancelled_24h||0}</b></div>
          <div><span>Toplam deneme</span><b>{s.total_attempts_24h||0}</b></div>
          <div><span>En eski bekleme</span><b>{age(Number(s.oldest_wait_seconds||0))}</b></div>
          <div><span>Outbox bekleyen</span><b>{s.outbox_pending||0}</b></div>
          <div><span>Takılı işlem</span><b>{s.stale_processing||0}</b></div>
          <div><span>Dead-letter</span><b>{s.dead_letter_messages||0}</b></div>
          <div><span>Worker heartbeat</span><b>{heartbeatAge==null?'Yok':age(heartbeatAge)}</b></div>
          <div><span>Son worker gecikmesi</span><b>{heartbeat?.last_latency_ms==null?'—':heartbeat.last_latency_ms+' ms'}</b></div>
        </div>
      </article>
    </section>

    <section className="card" style={{marginTop:16}}>
      <div className="section-heading"><span>DAYANIKLILIK POLİTİKASI</span><h2>Otomatik Retry</h2></div>
      <p>Geçici hata alan işler sırasıyla yaklaşık <b>1 dakika → 5 dakika → 30 dakika → 2 saat</b> aralıklarla yeniden denenir. Maksimum deneme sayısı dolarsa işlem silinmez; <b>Manuel İnceleme</b> durumuna alınır.</p>
      <div className="notice">
        <b>Kritik ticari işlemler ayrı ele alınır.</b>
        <span>Ödeme, Credit, teklif kabulü ve işlem kapanışı gibi işler sonradan körlemesine uygulanmaz; çalıştırılmadan önce güncel yetki, bakiye ve işlem durumu yeniden doğrulanır.</span>
      </div>
      <div className="notice">
        <b>Worker arızası kendi kuyruğuna emanet edilmez.</b>
        <span>Heartbeat kesilir veya işler takılırsa Platform Sahibi uyarısı kuyruktan bağımsız yazılır; böylece asıl worker durmuş olsa bile sorun görünür kalır.</span>
      </div>
    </section>

    <section className="card" style={{marginTop:16}}>
      <div className="section-heading"><span>İŞ TÜRÜ SAĞLIĞI</span><h2>Son 24 Saat Performansı</h2></div>
      {!(typeMetrics||[]).length?<p className="muted">Henüz performans verisi yok.</p>:<div className="admin-report-table">
        <div className="admin-report-table-head"><span>İş Türü</span><span>Bekleyen</span><span>Retry</span><span>Manuel</span><span>Tamamlanan</span><span>Ort. Süre</span><span>Maks. Süre</span></div>
        {(typeMetrics||[]).map((m:any)=><div className="admin-report-table-row" key={m.job_type}>
          <b>{m.job_type}</b><span>{m.queued||0}</span><span>{m.retrying||0}</span><span>{m.manual_review||0}</span><span>{m.completed_24h||0}</span>
          <span>{m.avg_duration_ms==null?'—':m.avg_duration_ms+' ms'}</span><span>{m.max_duration_ms==null?'—':m.max_duration_ms+' ms'}</span>
        </div>)}
      </div>}
    </section>

    <section className="card" style={{marginTop:16}}>
      <div className="section-heading"><span>İŞ DEFTERİ</span><h2>Son Kuyruk Kayıtları</h2></div>
      {!(jobs||[]).length?<p className="muted">Henüz kuyruk kaydı yok.</p>:<div className="operation-list">
        {(jobs||[]).map((j:any)=><div className="operation-row" key={j.id}>
          <span className="operation-module">{statusLabel[j.status]||j.status}</span>
          <div>
            <b>{j.job_type}</b>
            <small>{j.id} · {fmtDate(j.created_at)}</small>
            {j.last_error&&<small className="error">{j.last_error}</small>}
          </div>
          <small>Öncelik {j.priority||50} · Deneme {j.attempts}/{j.max_attempts}</small>
          <em>{j.available_at?fmtDate(j.available_at):'—'}</em>
          {canManage&&<div className="actions">
            {['retry','manual_review'].includes(j.status)&&<ActionForm action={adminRetrySystemJob}>
              <input type="hidden" name="job_id" value={j.id}/>
              <button className="btn gold">Tekrar Dene</button>
            </ActionForm>}
            {['queued','retry','manual_review'].includes(j.status)&&<ActionForm action={adminCancelSystemJob} confirmMessage="Bu kuyruk işi iptal edilecek. Devam edilsin mi?">
              <input type="hidden" name="job_id" value={j.id}/>
              <button className="btn ghost">İptal</button>
            </ActionForm>}
          </div>}
        </div>)}
      </div>}
    </section>
  </main>
}

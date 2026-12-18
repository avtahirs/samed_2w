'use client'

import {useContextHelp} from '@/components/HelpProvider'

export default function HelpSettingsToggle(){
  const help=useContextHelp()
  if(!help)return null
  return <div className="card help-settings-card">
    <div>
      <div className="eyebrow">KULLANIM YARDIMI</div>
      <h3>Açıklamalar ve yönlendirmeler</h3>
      <p className="muted">WEONDU’nun buton ve kavramlarında bağlamsal açıklamalar gösterilir. Sistemi öğrendiğinizde kapatabilir, istediğiniz zaman yeniden açabilirsiniz.</p>
    </div>
    <button type="button" className={help.enabled?'btn ghost':'btn gold'} onClick={()=>help.setEnabled(!help.enabled)}>
      {help.enabled?'Açıklamaları Kapat':'Açıklamaları Aç'}
    </button>
  </div>
}

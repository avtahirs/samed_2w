import {statusLabel,statusTone} from '@/lib/ui-labels'

export default function StatusBadge({status,className=''}:{status?:string|null,className?:string}){
  return <span className={['badge','status-badge','status-'+statusTone(status),className].filter(Boolean).join(' ')}>
    {statusLabel(status)}
  </span>
}

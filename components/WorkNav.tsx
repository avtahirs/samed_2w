import SectionNav, {type SectionNavGroup} from '@/components/SectionNav'

export type WorkPermissions={
  can_publish?:boolean
  can_manage_jobs?:boolean
  can_view_applicants?:boolean
  can_review_applications?:boolean
  can_decide_applications?:boolean
}

export default function WorkNav({permissions}:{role?:string|null,permissions?:WorkPermissions|null}){
  const employerItems=[
    ...(permissions?.can_manage_jobs||permissions?.can_view_applicants?[{href:'/work/jobs',label:'İlanlarım'}]:[]),
    ...(permissions?.can_publish?[{href:'/work/jobs/new',label:'İlan Yayınla',emphasis:true}]:[])
  ]
  const groups:SectionNavGroup[]=employerItems.length
    ?[{label:'İşveren',items:employerItems}]
    :[]
  return groups.length?<SectionNav groups={groups} variant="work"/>:null
}

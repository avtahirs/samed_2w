'use client'

import Link from 'next/link'
import {usePathname} from 'next/navigation'

export type SectionNavGroup={
  label:string
  items:{href:string,label:string,emphasis?:boolean,activeOn?:string[]}[]
}

function pathMatches(pathname:string,prefix:string){
  return pathname===prefix||pathname.startsWith(prefix+'/')
}

function activeHref(pathname:string,groups:SectionNavGroup[]){
  const matches=groups.flatMap(g=>g.items)
    .filter(item=>pathMatches(pathname,item.href)||(item.activeOn||[]).some(prefix=>pathMatches(pathname,prefix)))
    .sort((a,b)=>b.href.length-a.href.length)
  return matches[0]?.href||''
}

export default function SectionNav({groups,variant='business'}:{groups:SectionNavGroup[],variant?:'business'|'work'|'admin'}){
  const pathname=usePathname()
  const active=activeHref(pathname,groups)

  if(variant==='admin'){
    return <details className="tree-section-nav tree-section-nav-admin" open>
      <summary>Yönetim Bölümleri</summary>
      <div className="tree-section-nav-body">
        {groups.map(group=><details className="tree-section-nav-group" key={group.label} open>
          <summary>{group.label}</summary>
          <nav aria-label={group.label}>
            {group.items.map(item=><Link
              key={item.href}
              href={item.href}
              className={[
                active===item.href?'active':'',
                item.emphasis?'emphasis':''
              ].filter(Boolean).join(' ')}
            >{item.label}</Link>)}
          </nav>
        </details>)}
      </div>
    </details>
  }

  return <div className={'section-nav section-nav-'+variant}>
    {groups.map(group=><div className="section-nav-group" key={group.label}>
      <span className="section-nav-label">{group.label}</span>
      <nav aria-label={group.label}>
        {group.items.map(item=><Link
          key={item.href}
          href={item.href}
          className={[
            active===item.href?'active':'',
            item.emphasis?'emphasis':''
          ].filter(Boolean).join(' ')}
        >{item.label}</Link>)}
      </nav>
    </div>)}
  </div>
}

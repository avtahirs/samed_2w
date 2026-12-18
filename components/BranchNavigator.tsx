'use client'

import Link from 'next/link'
import {useEffect,useMemo,useState} from 'react'
import {usePathname} from 'next/navigation'

export type BranchNavItem={
  href:string
  label:string
  description?:string
  emphasis?:boolean
  activeOn?:string[]
}

export type BranchNavGroup={
  label:string
  description?:string
  items:BranchNavItem[]
}

function pathMatches(pathname:string,prefix:string){
  if(prefix.startsWith('#'))return false
  return pathname===prefix||pathname.startsWith(prefix+'/')
}

export default function BranchNavigator({
  title,
  groups,
  variant='admin',
  eyebrow='İŞLEM AĞACI'
}:{
  title:string
  groups:BranchNavGroup[]
  variant?:'admin'|'company'
  eyebrow?:string
}){
  const pathname=usePathname()
  const activeGroup=useMemo(()=>groups.findIndex(group=>group.items.some(item=>
    pathMatches(pathname,item.href)||(item.activeOn||[]).some(prefix=>pathMatches(pathname,prefix))
  )),[pathname,groups])

  const [openIndex,setOpenIndex]=useState(activeGroup>=0?activeGroup:0)

  useEffect(()=>{
    if(activeGroup>=0)setOpenIndex(activeGroup)
  },[activeGroup])

  return <section className={'branch-navigator branch-navigator-'+variant} aria-label={title}>
    <div className="branch-navigator-head">
      <div><span>{eyebrow}</span><h2>{title}</h2></div>
      <small>Bir başlık açın ve yapmak istediğiniz işlemi seçin.</small>
    </div>

    <div className="branch-tree">
      {groups.map((group,index)=>{
        const open=openIndex===index
        return <div className={'branch-tree-group '+(open?'open':'')} key={group.label}>
          <button
            type="button"
            className="branch-tree-group-button"
            onClick={()=>setOpenIndex(open?-1:index)}
            aria-expanded={open}
          >
            <span className="branch-node-dot"/>
            <span className="branch-tree-copy"><b>{group.label}</b>{group.description&&<small>{group.description}</small>}</span>
            <span className="branch-chevron" aria-hidden="true">{open?'−':'+'}</span>
          </button>

          {open&&<nav className="branch-tree-items" aria-label={group.label}>
            {group.items.map(item=>{
              const active=pathMatches(pathname,item.href)||(item.activeOn||[]).some(prefix=>pathMatches(pathname,prefix))
              return <Link
                key={item.href}
                href={item.href}
                className={['branch-tree-link',active?'active':'',item.emphasis?'emphasis':''].filter(Boolean).join(' ')}
              >
                <span className="branch-leaf-dot"/>
                <span><b>{item.label}</b>{item.description&&<small>{item.description}</small>}</span>
              </Link>
            })}
          </nav>}
        </div>
      })}
    </div>
  </section>
}

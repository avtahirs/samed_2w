'use client'

import {useEffect} from 'react'
import {translateUiText} from '@/lib/i18n-ui'
import type {Locale} from '@/lib/i18n'

const ATTRIBUTES=['placeholder','aria-label','title'] as const

function translateElement(root:ParentNode,locale:Locale){
  if(locale!=='en')return

  const walker=document.createTreeWalker(root,NodeFilter.SHOW_TEXT,{
    acceptNode(node){
      const parent=node.parentElement
      if(!parent)return NodeFilter.FILTER_REJECT
      if(parent.closest('[data-no-translate]'))return NodeFilter.FILTER_REJECT
      if(['SCRIPT','STYLE','CODE','PRE','TEXTAREA'].includes(parent.tagName))return NodeFilter.FILTER_REJECT
      return NodeFilter.FILTER_ACCEPT
    }
  })

  const nodes:Text[]=[]
  while(walker.nextNode())nodes.push(walker.currentNode as Text)
  for(const node of nodes){
    const next=translateUiText(locale,node.nodeValue||'')
    if(next!==node.nodeValue)node.nodeValue=next
  }

  const elements=(root instanceof Element?[root,...root.querySelectorAll('*')]:[...root.querySelectorAll('*')]) as Element[]
  for(const el of elements){
    if(el.closest('[data-no-translate]'))continue
    for(const attr of ATTRIBUTES){
      const value=el.getAttribute(attr)
      if(!value)continue
      const next=translateUiText(locale,value)
      if(next!==value)el.setAttribute(attr,next)
    }
  }
}

export default function UiLanguageBridge({locale}:{locale:Locale}){
  useEffect(()=>{
    if(locale!=='en')return
    translateElement(document.body,locale)
    const observer=new MutationObserver(records=>{
      for(const record of records){
        if(record.type==='characterData'&&record.target.parentNode){
          translateElement(record.target.parentNode,locale)
          continue
        }
        for(const node of record.addedNodes){
          if(node.nodeType===Node.ELEMENT_NODE)translateElement(node as Element,locale)
          else if(node.nodeType===Node.TEXT_NODE&&node.parentNode)translateElement(node.parentNode,locale)
        }
      }
    })
    observer.observe(document.body,{subtree:true,childList:true,characterData:true})
    return()=>observer.disconnect()
  },[locale])

  return null
}

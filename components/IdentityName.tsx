export default function IdentityName({name,imageUrl,kind='person',className=''}:{name:string,imageUrl?:string|null,kind?:'person'|'company'|'brand',className?:string}){
  const initials=String(name||'WEONDU').trim().split(/\s+/).filter(Boolean).slice(0,2).map(x=>x[0]).join('').toUpperCase().slice(0,2)||'W'
  return <span className={'identity-name '+kind+' '+className}><span className="identity-name-avatar" aria-hidden="true">{imageUrl?<img src={imageUrl} alt=""/>:<span>{initials}</span>}</span><span className="identity-name-text">{name}</span></span>
}

const value=(name:string)=>process.env[name]?.trim()||''

export function legalIdentity(){
 const identity={
  operator:value('NEXT_PUBLIC_LEGAL_OPERATOR_NAME'),
  address:value('NEXT_PUBLIC_LEGAL_OPERATOR_ADDRESS'),
  registry:value('NEXT_PUBLIC_LEGAL_OPERATOR_REGISTRY'),
  contact:value('NEXT_PUBLIC_LEGAL_CONTACT'),
 }
 return {...identity,complete:Object.values(identity).every(Boolean)}
}

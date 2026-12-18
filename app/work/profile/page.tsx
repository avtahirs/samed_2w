import {redirect} from 'next/navigation'
import {requireUser} from '@/lib/auth'

export default async function LegacyWorkProfile(){
  const {user}=await requireUser()
  redirect('/kullanici/'+user.id)
}

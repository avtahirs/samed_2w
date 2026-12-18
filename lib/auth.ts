import { redirect } from 'next/navigation'
import { createClient } from '@/lib/supabase/server'

export type AppRole = 'customer' | 'provider' | 'professional' | 'admin'

export async function requireUser(options:{allowMfaSetup?:boolean} = {}) {
  const supabase = await createClient()
  const { data: { user } } = await supabase.auth.getUser()
  if (!user) redirect('/auth/login')
  const { data: profile, error } = await supabase.from('profiles').select('*').eq('id', user.id).single()
  if (error || !profile) {
    await supabase.auth.signOut()
    redirect('/auth/login?error=' + encodeURIComponent('Hesap profili bulunamadı. Destek ile iletişime geçin.'))
  }
  if (!profile.is_active) { await supabase.auth.signOut(); redirect('/auth/login?error=' + encodeURIComponent('Hesabınız askıya alınmış.')) }
  return { supabase, user, profile }
}

export async function requireRole(...roles: AppRole[]) {
  const ctx = await requireUser()
  if (!roles.includes(ctx.profile.role)) redirect('/dashboard')
  if (ctx.profile.role === 'customer' || ctx.profile.role === 'provider') {
    const { data: member, error } = await ctx.supabase.from('company_members').select('company_id').eq('user_id',ctx.user.id).maybeSingle()
    if (error) throw error
    if (!member) redirect('/onboarding')
  }
  if (ctx.profile.role === 'professional') {
    const { data: professional, error } = await ctx.supabase.from('professional_profiles').select('user_id').eq('user_id',ctx.user.id).maybeSingle()
    if (error) throw error
    if (!professional) redirect('/work/profile')
  }
  return ctx
}


export async function requireCompanyUser() {
  const ctx = await requireUser()
  if (ctx.profile.role === 'admin') redirect('/admin')
  const { data: companyId, error: companyError } = await ctx.supabase.rpc('current_company_id')
  if (companyError) throw companyError
  if (!companyId) redirect('/dashboard?context=personal')
  const { data: member, error } = await ctx.supabase
    .from('company_members')
    .select('member_role')
    .eq('user_id',ctx.user.id)
    .eq('company_id',companyId)
    .maybeSingle()
  if (error) throw error
  if (!member) redirect('/dashboard?context=personal')
  return { ...ctx, companyId: companyId as string, memberRole: member.member_role as string }
}

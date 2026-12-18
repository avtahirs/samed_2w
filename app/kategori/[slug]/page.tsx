import DirectoryPage from '@/components/DirectoryPage'
export default async function Page({params}:{params:Promise<{slug:string}>}){const {slug}=await params;return <DirectoryPage level="category" slug={slug}/>}

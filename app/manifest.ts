import type { MetadataRoute } from 'next'
export default function manifest(): MetadataRoute.Manifest {
  return {
    name:'WEONDU', short_name:'WEONDU', description:'WEONDU — içeriği fırsata, talebi güvenli işleme dönüştüren küresel iş ağı.',
    start_url:'/', display:'standalone', background_color:'#f5f7fb', theme_color:'#0b1736',
    // Add icons only when the approved WEONDU asset is supplied.
    icons:[]
  }
}

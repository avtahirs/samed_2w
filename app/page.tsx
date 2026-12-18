export default function Home() {
  return (
    <main
      style={{
        position: 'fixed',
        inset: 0,
        zIndex: 9999,
        overflow: 'hidden',
        background: '#ffffff',
        display: 'flex',
        alignItems: 'center',
        justifyContent: 'center',
      }}
    >
      <img
        src="/weondu-holding.webp"
        alt="WEONDU — Content Into Opportunity"
        style={{
          display: 'block',
          width: '100vw',
          height: '100vh',
          objectFit: 'contain',
          objectPosition: 'center center',
        }}
      />
    </main>
  )
}

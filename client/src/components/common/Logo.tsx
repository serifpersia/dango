import React, { useId } from 'react'
import styles from './Logo.module.css'

interface LogoProps {
  className?: string
  collapsed?: boolean
}

const DangoMark: React.FC = () => {
  const clip = `dango-bite-${useId().replace(/[^a-zA-Z0-9_-]/g, '')}`
  return (
    <svg className={styles.img} viewBox="0 0 512 512" fill="currentColor" aria-hidden="true">
      <defs>
        <clipPath id={clip}>
          <path
            clipRule="evenodd"
            d="M0 0H512V512H0Z M191 321 m-122 0 a122 122 0 1 0 244 0 a122 122 0 1 0 -244 0"
          />
        </clipPath>
      </defs>
      <g fill="none" stroke="currentColor" strokeWidth="32" strokeLinecap="round">
        <path d="M54.8 367.5 A230 230 0 0 1 367.5 54.8" />
        <path d="M457.2 144.5 A230 230 0 0 1 144.5 457.2" />
      </g>
      <g stroke="currentColor" strokeWidth="32" strokeLinecap="round">
        <line x1="30" y1="482" x2="191" y2="321" />
        <line x1="321" y1="191" x2="482" y2="30" />
      </g>
      <circle cx="321" cy="191" r="96" clipPath={`url(#${clip})`} />
      <circle cx="191" cy="321" r="96" />
    </svg>
  )
}

const Logo: React.FC<LogoProps> = ({ className, collapsed }) => (
  <span
    className={className ? `${styles.logo} ${className}` : styles.logo}
    role="img"
    aria-label="dango"
  >
    <DangoMark />
    {!collapsed && <span className={styles.word}>dango</span>}
  </span>
)

export default Logo

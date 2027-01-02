import React from 'react'
import styles from './Logo.module.css'

interface LogoProps {
  className?: string
  collapsed?: boolean
}

const DangoMark: React.FC = () => (
  <img src="/logo.png" alt="" aria-hidden="true" draggable={false} className={styles.img} />
)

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

import React from 'react'
import styles from './DangoMark.module.css'

interface DangoMarkProps {
  size?: number
  className?: string
}

const DangoMark: React.FC<DangoMarkProps> = ({ size = 150, className }) => (
  <img
    src="/logo.svg"
    alt=""
    aria-hidden="true"
    draggable={false}
    className={className ? `${styles.mark} ${className}` : styles.mark}
    style={{ width: size }}
  />
)

export default DangoMark

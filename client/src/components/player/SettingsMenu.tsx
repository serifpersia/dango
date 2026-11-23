import React from 'react'
import Icon from '../common/Icon'

export interface SettingsMenuClasses {
  item: string
  active?: string
  value?: string
}

interface SettingsNavItemProps {
  classes: SettingsMenuClasses
  label: React.ReactNode
  value?: React.ReactNode
  onClick: () => void
}

export function SettingsNavItem({ classes, label, value, onClick }: SettingsNavItemProps) {
  return (
    <button type="button" className={classes.item} onClick={onClick}>
      {label}
      {value !== undefined && <span className={classes.value}>{value}</span>}
    </button>
  )
}

interface SettingsToggleItemProps {
  classes: SettingsMenuClasses
  label: React.ReactNode
  checked: boolean
  value?: React.ReactNode
  onToggle: () => void
}

export function SettingsToggleItem({
  classes,
  label,
  checked,
  value,
  onToggle,
}: SettingsToggleItemProps) {
  const activeClass = checked && classes.active ? classes.active : ''
  return (
    <button
      type="button"
      className={`${classes.item} ${activeClass}`}
      onClick={onToggle}
      aria-pressed={checked}
    >
      {label}
      {value !== undefined ? <span className={classes.value}>{value}</span> : null}
      {value === undefined && checked && <Icon name="check" size={12} />}
    </button>
  )
}

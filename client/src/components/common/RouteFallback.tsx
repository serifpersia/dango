import styles from './RouteFallback.module.css'

export default function RouteFallback() {
  return (
    <div className={styles.wrap} aria-hidden="true">
      <div className={styles.hero} />
      <div className={styles.row}>
        <div className={styles.card} />
        <div className={styles.card} />
        <div className={styles.card} />
        <div className={styles.card} />
      </div>
    </div>
  )
}

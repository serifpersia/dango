import { expect, it } from 'vitest'
import MediaPlayerBar from './MediaPlayerBar'
import styles from './MediaPlayerBar.module.css'

type Props = Record<string, unknown>

function collect(node: unknown, visit: (props: Props) => void) {
  if (Array.isArray(node)) {
    node.forEach((child) => collect(child, visit))
    return
  }
  if (!node || typeof node !== 'object') return
  const props = (node as { props?: Props }).props
  if (!props) return
  visit(props)
  collect(props.children, visit)
}

function render(overrides: Partial<Parameters<typeof MediaPlayerBar>[0]> = {}) {
  const props = {
    label: 'Player',
    title: 'Track',
    isPlaying: false,
    onTogglePlay: () => {},
    ...overrides,
  }
  const labels: string[] = []
  let rootClass = ''
  collect(MediaPlayerBar(props), (node) => {
    if (typeof node['aria-label'] === 'string') labels.push(node['aria-label'])
    if (typeof node.className === 'string' && node.role === 'region') rootClass = node.className
  })
  return { labels, rootClass }
}

it('shows seek slider and seek buttons only for seekable media', () => {
  const seekable = render({
    progress: 0.5,
    onSeek: () => {},
    onPrev: () => {},
    onNext: () => {},
    onSeekBy: () => {},
  })
  expect(seekable.labels).toContain('Seek')
  expect(seekable.labels).toContain('Rewind 10 seconds')
  expect(seekable.labels).toContain('Forward 10 seconds')
  expect(seekable.labels).toContain('Previous')
  expect(seekable.labels).toContain('Next')

  const live = render({ onPrev: () => {}, onNext: () => {} })
  expect(live.labels).not.toContain('Seek')
  expect(live.labels).not.toContain('Rewind 10 seconds')
  expect(live.labels).toContain('Play')
  expect(live.labels).toContain('Previous')
})

it('applies docked and hidden classes', () => {
  const { rootClass } = render({ docked: true, hidden: true })
  expect(rootClass.split(' ')).toContain(styles.playerBarDocked)
  expect(rootClass.split(' ')).toContain(styles.playerBarDockedHidden)
})

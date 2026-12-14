// Icônes SVG simples (traits 24×24), décoratives : toujours accompagnées d'un texte.
import { defineComponent, h, type PropType } from 'vue'

type Shape = [tag: 'path' | 'circle' | 'rect', attrs: Record<string, string | number>]

const icons = {
  'check-circle': [['circle', { cx: 12, cy: 12, r: 9 }], ['path', { d: 'm8.5 12.5 2.5 2.5 4.5-5' }]],
  alert: [['path', { d: 'M12 3.5 2.8 19.5h18.4Z' }], ['path', { d: 'M12 10v4' }], ['path', { d: 'M12 17h.01' }]],
  'x-circle': [['circle', { cx: 12, cy: 12, r: 9 }], ['path', { d: 'm9 9 6 6' }], ['path', { d: 'm15 9-6 6' }]],
  'help-circle': [
    ['circle', { cx: 12, cy: 12, r: 9 }],
    ['path', { d: 'M9.6 9.4a2.5 2.5 0 1 1 3.4 2.4c-.6.3-1 .8-1 1.5v.4' }],
    ['path', { d: 'M12 17h.01' }],
  ],
  info: [['circle', { cx: 12, cy: 12, r: 9 }], ['path', { d: 'M12 11v5' }], ['path', { d: 'M12 8h.01' }]],
  server: [
    ['rect', { x: 3, y: 4, width: 18, height: 7, rx: 2 }],
    ['rect', { x: 3, y: 13, width: 18, height: 7, rx: 2 }],
    ['path', { d: 'M7 7.5h.01' }],
    ['path', { d: 'M7 16.5h.01' }],
  ],
  drive: [
    ['rect', { x: 3, y: 13, width: 18, height: 7, rx: 2 }],
    ['path', { d: 'M4 13.5 6.5 5h11l2.5 8.5' }],
    ['path', { d: 'M7 16.5h.01' }],
    ['path', { d: 'M10.5 16.5h.01' }],
  ],
  cpu: [
    ['rect', { x: 6, y: 6, width: 12, height: 12, rx: 1.5 }],
    ['rect', { x: 9.5, y: 9.5, width: 5, height: 5 }],
    ['path', { d: 'M9 2.5V6M15 2.5V6M9 18v3.5M15 18v3.5M2.5 9H6M2.5 15H6M18 9h3.5M18 15h3.5' }],
  ],
  shield: [
    ['path', { d: 'M12 3 4.5 6v5.5c0 4.6 3.2 8 7.5 9.5 4.3-1.5 7.5-4.9 7.5-9.5V6Z' }],
    ['path', { d: 'm9 12 2 2 4-4' }],
  ],
  network: [
    ['rect', { x: 9, y: 3, width: 6, height: 5, rx: 1 }],
    ['rect', { x: 3, y: 16, width: 6, height: 5, rx: 1 }],
    ['rect', { x: 15, y: 16, width: 6, height: 5, rx: 1 }],
    ['path', { d: 'M12 8v6M6 16v-2h12v2' }],
  ],
  history: [['path', { d: 'M3.5 12a8.5 8.5 0 1 0 2.6-6.1' }], ['path', { d: 'M3.5 4v4h4' }], ['path', { d: 'M12 7.5V12l3 2' }]],
  archive: [
    ['rect', { x: 3, y: 4, width: 18, height: 5, rx: 1 }],
    ['path', { d: 'M5 9v10a2 2 0 0 0 2 2h10a2 2 0 0 0 2-2V9' }],
    ['path', { d: 'M10 13h4' }],
  ],
  printer: [
    ['path', { d: 'M7 9V3h10v6' }],
    ['rect', { x: 3, y: 9, width: 18, height: 8, rx: 2 }],
    ['rect', { x: 7, y: 14, width: 10, height: 7 }],
  ],
  download: [['path', { d: 'M12 3v12' }], ['path', { d: 'm7 10 5 5 5-5' }], ['path', { d: 'M5 21h14' }]],
  gauge: [['path', { d: 'M3.6 17a9 9 0 1 1 16.8 0' }], ['path', { d: 'm12 14 4-4' }]],
  terminal: [['rect', { x: 3, y: 4, width: 18, height: 16, rx: 2 }], ['path', { d: 'm7 9 3 3-3 3' }], ['path', { d: 'M13 15h4' }]],
  windows: [
    ['path', { d: 'M4 5.5 10.5 4.6v6.9H4Z' }],
    ['path', { d: 'M13 4.3 20 3.3v8.2h-7Z' }],
    ['path', { d: 'M4 13h6.5v6.9L4 19Z' }],
    ['path', { d: 'M13 13h7v7.7l-7-1Z' }],
  ],
  search: [['circle', { cx: 11, cy: 11, r: 7 }], ['path', { d: 'm20 20-3.5-3.5' }]],
  'arrow-up': [['path', { d: 'M12 19V5' }], ['path', { d: 'm6 11 6-6 6 6' }]],
  list: [['path', { d: 'M9 6h11M9 12h11M9 18h11' }], ['path', { d: 'M4 6h.01M4 12h.01M4 18h.01' }]],
} satisfies Record<string, Shape[]>

export type IconName = keyof typeof icons

export default defineComponent({
  name: 'AppIcon',
  props: {
    name: { type: String as PropType<IconName>, required: true },
  },
  setup(props) {
    return () =>
      h(
        'svg',
        { class: 'icon', viewBox: '0 0 24 24', 'aria-hidden': 'true', focusable: 'false' },
        (icons[props.name] as Shape[]).map(([tag, attrs]) => h(tag, attrs)),
      )
  },
})

/** Colored pencil illustrations. Accessible names belong to their controls. */
type Drawing = 'home' | 'plans' | 'books' | 'alarm' | 'stats' | 'calendar' | 'notebook' |
  'palette' | 'hourglass' | 'check' | 'tomato' | 'flame' | 'ribbon' | 'bell' | 'moon' | 'sun'

export function Sketch({ name }: { name: Drawing }) {
  return <img className="sketch" src={`/icons/${name}.png`} alt="" width="32" height="32" draggable={false} />
}

export function icon(name: Drawing) {
  return function PageIcon() { return <Sketch name={name} /> }
}

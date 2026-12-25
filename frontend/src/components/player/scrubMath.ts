/** The least room between two chapter marks on the bar, in pixels: closer
 * together they cut it into crumbs. */
const MARK_ROOM = 6;

/** The chapters marked on a bar `width` pixels wide: none at the very ends,
 * and of those too close together the first. */
export function chapterMarks(times: number[], duration: number, width: number): number[] {
  if (!(duration > 0) || !(width > 0)) return [];
  const out: number[] = [];
  let last = 0;
  for (const t of [...times].sort((a, b) => a - b)) {
    if (t <= 0.5 || t >= duration - 0.5) continue;
    const x = (t / duration) * width;
    if (x - last < MARK_ROOM || width - x < MARK_ROOM) continue;
    out.push(t);
    last = x;
  }
  return out;
}

/** Whether the picture follows a drag to t. Not into the last seconds while
 * playing: the film would run out, and the next one start, under the pointer. */
export function followsDrag(t: number, duration: number, playing: boolean): boolean {
  return !playing || t < duration - Math.min(5, duration * 0.05);
}

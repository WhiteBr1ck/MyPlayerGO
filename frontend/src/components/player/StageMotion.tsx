import React from 'react';
import type { SongLyrics } from '../../lib/bridge';

/** What takes another place when the words come or go. */
const MOVES = '.tt-unit, .tt-title, .tt-artist, .tt-album, .tt-chips';
const MOVE_MS = 680;
const MOVE_EASE = 'cubic-bezier(0.22, 1, 0.36, 1)';
const LEAVE_MS = 240;

interface Props {
  stage: React.RefObject<HTMLDivElement | null>;
  /** Whether the words have their place. */
  open: boolean;
  words: SongLyrics | null;
  still: boolean;
}

interface Before {
  boxes: Map<Element, { left: number; top: number; width: number; size: number }>;
  leaving: HTMLElement | null;
}

/** A box as it is seen: its place, width and letter size, a running move included. */
function seen(el: HTMLElement) {
  const r = el.getBoundingClientRect();
  const scale = el.offsetWidth > 0 ? r.width / el.offsetWidth : 1;
  return { left: r.left, top: r.top, width: r.width, size: parseFloat(getComputedStyle(el).fontSize) * scale };
}

/**
 * The words coming and going on the music screen. The layout changes at
 * once; the record (or cover) and the names are put back where they were
 * and glide to their new places, transforms only. The words that go are a
 * copy that fades out where they stood. A class, for the one moment React
 * gives before it changes the page (getSnapshotBeforeUpdate): turned round
 * half way, everything goes on from where it is.
 */
export class StageMotion extends React.Component<Props> {
  private running = new Map<Element, Animation>();

  getSnapshotBeforeUpdate(prev: Props): Before | null {
    const stage = this.props.stage.current;
    if (!stage || this.props.still) return null;
    const moved = prev.open !== this.props.open;
    const gone = prev.words !== null && prev.words !== this.props.words;
    if (!moved && !gone) return null;
    const boxes: Before['boxes'] = new Map();
    if (moved) stage.querySelectorAll<HTMLElement>(MOVES).forEach((el) => boxes.set(el, seen(el)));
    return { boxes, leaving: gone ? this.copyWords(stage) : null };
  }

  componentDidUpdate(_p: Props, _s: unknown, before?: Before | null) {
    const stage = this.props.stage.current;
    if (!stage || !before) return;
    this.fade(stage, before.leaving);
    before.boxes.forEach((from, el) => {
      if (!el.isConnected) return;
      this.running.get(el)?.cancel();
      const to = seen(el as HTMLElement);
      if (!to.width || !from.width) return;
      const scale = el.classList.contains('tt-unit') ? from.width / to.width : from.size / to.size;
      const dx = from.left - to.left;
      const dy = from.top - to.top;
      if (Math.abs(dx) < 0.5 && Math.abs(dy) < 0.5 && Math.abs(scale - 1) < 0.002) return;
      const a = el.animate(
        [
          { transformOrigin: '0 0', transform: `translate(${dx.toFixed(2)}px, ${dy.toFixed(2)}px) scale(${scale.toFixed(4)})` },
          { transformOrigin: '0 0', transform: 'none' },
        ],
        { duration: MOVE_MS, easing: MOVE_EASE },
      );
      this.running.set(el, a);
      a.onfinish = () => this.running.delete(el);
    });
  }

  private copyWords(stage: HTMLElement): HTMLElement | null {
    const el = stage.querySelector<HTMLElement>('.tt-lyrics:not([data-leaving])');
    if (!el || !el.childElementCount) return null;
    const r = el.getBoundingClientRect();
    const s = stage.getBoundingClientRect();
    const copy = el.cloneNode(true) as HTMLElement;
    copy.dataset.leaving = '';
    copy.setAttribute('aria-hidden', 'true');
    copy.dataset.top = String(el.scrollTop);
    Object.assign(copy.style, { left: `${r.left - s.left}px`, top: `${r.top - s.top}px`, width: `${r.width}px`, height: `${r.height}px`, textAlign: getComputedStyle(el).textAlign });
    return copy;
  }

  private fade(stage: HTMLElement, copy: HTMLElement | null) {
    if (!copy) return;
    stage.append(copy);
    copy.scrollTop = Number(copy.dataset.top);
    copy.animate([{ opacity: 1, transform: 'none' }, { opacity: 0, transform: 'translateY(-10px)' }], { duration: LEAVE_MS, easing: 'ease-out', fill: 'forwards' }).onfinish = () => copy.remove();
  }

  render() {
    return null;
  }
}

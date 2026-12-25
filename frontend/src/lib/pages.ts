import { createContext, useEffect, useRef, type DependencyList } from 'react';
import type { MainNavId } from '../types/app';

/*
 * The pages one came through, the shown one last. Those under it stay
 * mounted, hidden (MainApp), so going back shows them as they were left.
 */
export interface Page {
  id: number;
  nav: MainNavId;
}

/** How many are kept: each may hold hundreds of cards. */
export const KEEP_PAGES = 5;

let seq = 0;

export function firstPage(nav: MainNavId): Page[] {
  return [{ id: ++seq, nav }];
}

/** Opens a page over the shown one; the shown one again changes nothing. */
export function openPage(pages: Page[], nav: MainNavId): Page[] {
  if (pages[pages.length - 1]?.nav === nav) return pages;
  return [...pages, { id: ++seq, nav }].slice(-KEEP_PAGES);
}

export function closePage(pages: Page[]): Page[] {
  return pages.length > 1 ? pages.slice(0, -1) : pages;
}

/** Without the pages of something removed; the shown one among them gives way to `instead`. */
export function dropPages(pages: Page[], gone: (nav: MainNavId) => boolean, instead: MainNavId): Page[] {
  if (!pages.some((p) => gone(p.nav))) return pages;
  const left = pages.filter((p) => !gone(p.nav));
  return gone(pages[pages.length - 1].nav) ? openPage(left, instead) : left;
}

/** Which page a component is on. */
export const PageContext = createContext(0);

function same(a: DependencyList, b: DependencyList): boolean {
  return a.length === b.length && a.every((x, i) => Object.is(x, b[i]));
}

/** An effect for a change only: not on the first showing, nor when a kept
 * page is shown again, which runs its effects anew. */
export function useChanged(fn: () => void, deps: DependencyList) {
  const seen = useRef(deps);
  useEffect(() => {
    if (same(seen.current, deps)) return;
    seen.current = deps;
    fn();
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, deps);
}

/* ---------- Where one was on a page ---------- */

export interface Place {
  top: number;
  focus: HTMLElement | null;
}

export const mainScroll = () => document.querySelector<HTMLElement>('[data-main-scroll]');

/** The scroll position and the focused card, read before the page is covered. */
export function takePlace(): Place {
  const el = mainScroll();
  const a = document.activeElement;
  return { top: el?.scrollTop ?? 0, focus: a instanceof HTMLElement && el?.contains(a) ? a : null };
}

export function toPlace(p: Place | undefined) {
  const el = mainScroll();
  if (!el) return;
  el.scrollTo({ top: p?.top ?? 0, behavior: 'instant' });
  if (p?.focus?.isConnected) p.focus.focus({ preventScroll: true });
}

/* ---------- What is kept of an account ---------- */

const forgets: (() => void)[] = [];

/** Called when another account takes over: whatever a module keeps goes. */
export function onForget(fn: () => void) {
  forgets.push(fn);
}

export function forgetAccount() {
  forgets.forEach((fn) => fn());
}

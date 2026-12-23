/** Marks each .anim-item that has come in (index.css), so that hiding its page
 * and showing it again doesn't animate it once more. */
export function installEnteredMarks() {
  document.addEventListener('animationend', (e) => {
    if (e.animationName === 'item-in' && e.target instanceof HTMLElement) e.target.setAttribute('data-in', '');
  });
}

/** Marks each .anim-item that has come in (index.css), so that hiding its page
 * and showing it again doesn't animate it once more. */
export function installEnteredMarks() {
  document.addEventListener('animationend', (e) => {
    if (e.target instanceof HTMLElement && (/^(item-in|page-in|dir-forward|dir-back|hero-copy-in)$/.test(e.animationName) || (e.animationName === 'fade-in' && 'once' in e.target.dataset))) e.target.setAttribute('data-in', '');
  });
}

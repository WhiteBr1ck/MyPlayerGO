import { useState } from 'react';

/** A title's logo to show, '' without one or once it failed to load (the
 * title is written instead), and what to call when it fails. */
export function useLogo(url: string | null | undefined): [string, () => void] {
  const [bad, setBad] = useState('');
  return [url && url !== bad ? url : '', () => setBad(url || '')];
}

import React, { useEffect, useState } from 'react';
import { useT, type MessageKey } from '../../i18n';
import { desktopBridge, errorMessage, isMyGoDesktop, onDesktopEvent } from '../../lib/bridge';
import { useSubTransLangs } from '../../lib/subTransLangs';
import type { SpeechState } from '../../types/app';
import { Switch } from '../ui/Primitives';
import { Select } from '../ui/Select';
import { PanelHead } from './PlayerPanels';
import { ExtDownload, extState, SUBTRANS_ID, useExtensions } from './playerExt';
import { fmtTime } from './Scrubber';

const PREVIEW: SpeechState = { phase: '', until: 0, lang: '', translate: false, canTranslate: true, into: 'zh-CN', both: false };
const SPOKEN: [string, MessageKey][] = [
  ['', 'speech.auto'],
  ['zh', 'speech.zh'],
  ['yue', 'speech.yue'],
  ['en', 'speech.en'],
  ['ja', 'speech.ja'],
  ['ko', 'speech.ko'],
];

/** 实时生成字幕's state, live. */
function useSpeech(translator: string): [SpeechState | null, (s: SpeechState) => void] {
  const [st, setSt] = useState<SpeechState | null>(isMyGoDesktop() ? null : PREVIEW);
  useEffect(() => {
    if (!isMyGoDesktop()) return;
    let live = true;
    void desktopBridge
      .speechGet()
      .then((s) => live && setSt(s))
      .catch(() => {});
    const off = onDesktopEvent<SpeechState>('myplayergo:speech', setSt);
    return () => {
      live = false;
      off();
    };
  }, [translator]);
  return [st, setSt];
}

/** 实时生成字幕: what is said in the film as subtitles, written a while ahead. */
export const SpeechPanel: React.FC<{ onBack: () => void; maxH: number }> = ({ onBack, maxH }) => {
  const tr = useT();
  const langs = useSubTransLangs();
  const { list: exts } = useExtensions();
  const translator = extState(exts, SUBTRANS_ID);
  const [st, setSt] = useSpeech(translator);
  const [refused, setRefused] = useState('');
  const run = (p: Promise<SpeechState>) => {
    setRefused('');
    p.then(setSt).catch((e) => setRefused(errorMessage(e)));
  };
  const on = st?.phase === 'starting' || st?.phase === 'running' || st?.phase === 'done';
  const bad = refused || (st?.phase === 'error' ? st.error : '') || st?.problem || '';
  const line = bad || (st?.phase === 'starting' ? tr('speech.starting') : st?.phase === 'running' ? tr('speech.until', { time: fmtTime(st.until) }) : st?.phase === 'paused' ? tr('speech.paused') : st?.phase === 'done' ? tr('speech.done') : '');
  const into = st?.translate && st.canTranslate ? st.into : '';
  return (
    <div className="flex flex-col" style={{ maxHeight: maxH }}>
      <PanelHead title={tr('speech.title')} onBack={onBack} />
      <div className="scroll-area min-h-0 flex-1 px-3 pb-3" style={{ scrollbarGutter: 'auto' }}>
        {st && (
          <div className="space-y-3.5 rounded-[14px] p-3.5" style={{ background: 'rgba(255,255,255,0.05)', boxShadow: 'inset 0 0 0 0.5px rgba(255,255,255,0.06)' }}>
            <div className="flex items-center justify-between gap-3">
              <span className="t-base text-white">{tr('speech.spoken')}</span>
              <Select ariaLabel={tr('speech.spoken')} width={150} value={st.lang} onChange={(v) => run(desktopBridge.speechOptions(v, into, st.both))} options={SPOKEN.map(([value, k]) => ({ value, label: tr(k) }))} />
            </div>
            {st.canTranslate && (
              <div className="flex items-center justify-between gap-3">
                <span className="t-base text-white">{tr('speech.translate')}</span>
                <Select ariaLabel={tr('speech.translate')} width={150} value={into} onChange={(v) => run(desktopBridge.speechOptions(st.lang, v, st.both))} options={[{ value: '', label: tr('speech.noTranslation') }, ...langs]} />
              </div>
            )}
            {into && (
              <div className="anim-fade flex items-center justify-between gap-3">
                <span className="t-base text-white">{tr('subTrans.both')}</span>
                <Switch darkSurface checked={st.both} onChange={(v) => run(desktopBridge.speechOptions(st.lang, into, v))} ariaLabel={tr('subTrans.both')} />
              </div>
            )}
            {translator === 'missing' && <ExtDownload id={SUBTRANS_ID} text={tr('speech.needTranslator')} />}
            <div className="flex items-center justify-between gap-3">
              <span role="status" className="t-xs t-num min-w-0 leading-[1.6]" style={{ color: bad ? 'rgba(255,200,120,0.85)' : 'rgba(255,255,255,0.55)' }}>
                {line || tr('speech.model')}
              </span>
              <button
                type="button"
                onClick={() => run(on ? desktopBridge.speechStop() : desktopBridge.speechStart())}
                className="ease-ui shrink-0 rounded-full px-3.5 py-1.5 text-[12px] font-medium text-white hover:bg-white/20"
                style={{ background: 'rgba(255,255,255,0.12)' }}
              >
                {on ? tr('common.stop') : st.phase === 'paused' ? tr('speech.goOn') : st.phase === 'error' ? tr('common.retry') : tr('speech.start')}
              </button>
            </div>
          </div>
        )}
      </div>
    </div>
  );
};

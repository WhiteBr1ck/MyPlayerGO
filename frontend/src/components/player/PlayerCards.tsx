import React, { useEffect, useState } from 'react';
import { IconButton } from '../ui/Primitives';
import { Glyph, IconStyleContext } from '../icons/Icon';
import type { TipRect } from '../ui/Tooltip';
import { FlatSlider, fmtTime } from './Scrubber';
import { trackMeta, trackName } from './tracks';
import { useViewport, type CardKind } from './popupLayer';
import type { PlayerController } from './usePlayer';
import type { MpvTrack } from '../../types/app';
import { EnhancePanel } from './EnhancePanel';
import { ChannelsCard } from './LiveBar';
import { DanmakuCard } from './DanmakuCard';
import { PlaylistCard } from './PlaylistCard';
import { SubTranslatePanel } from './SubTranslatePanel';
import { SpeechPanel } from './SpeechPanel';
import { SubSyncPanel } from './SubSyncPanel';
import { SPEECH_ID, SUBSYNC_ID, SUBTRANS_ID, useExtensions } from './playerExt';
import { OnlineSubsPanel } from './OnlineSubsPanel';
import { AspectPanel, AudioOutputPanel, ChaptersPanel, ChoiceRow, InfoPanel, PicturePanel, SubtitleStylePanel } from './PlayerPanels';
import { useT, type MessageKey } from '../../i18n';

export const SPEED_PRESETS = [0.5, 0.75, 1, 1.25, 1.5, 2, 3, 4];
export const SPEED_MIN = 0.25;
export const SPEED_MAX = 4;
/** Each menu's width: the small cards, and the wider panels. */
const CARD_W: Record<CardKind, number> = { speed: 300, subtitle: 356, audio: 344, picture: 364, aspect: 300, chapters: 336, info: 356, enhance: 364, channels: 372, danmaku: 344, playlist: 352 };
const LABEL_KEY: Record<CardKind, MessageKey> = {
  speed: 'player.cards.speed',
  subtitle: 'player.cards.subtitle',
  audio: 'player.cards.audio',
  picture: 'player.cards.picture',
  aspect: 'player.cards.aspect',
  chapters: 'player.cards.chapters',
  info: 'player.cards.info',
  enhance: 'player.cards.enhance',
  channels: 'iptv.player.channels',
  danmaku: 'danmaku.title',
  playlist: 'player.playlist.title',
};

export function fmtSpeed(s: number): string {
  return `${Number.isInteger(s) ? s.toFixed(1) : String(Math.round(s * 100) / 100)}×`;
}

/**
 * A menu that pops out of the button that opened it, arrow and all: one
 * thing per menu (speed, subtitles, audio, picture, aspect, chapters, media
 * information); the subtitle and audio cards open their second level (style,
 * output) in place. `anchor` is the button's rectangle in this page's
 * coordinates; it may lie below the page (the popup layer ends where the
 * player's bar begins), and the card then sits on the bottom edge.
 */
export const PlayerCard: React.FC<{
  kind: CardKind | null;
  anchor: TipRect | null;
  ctl: PlayerController;
  onClose: () => void;
}> = ({ kind, anchor, ctl, onClose }) => {
  const tr = useT();
  // Keep the last card mounted while it animates out.
  const [shown, setShown] = useState<{ kind: CardKind; anchor: TipRect } | null>(null);
  const [state, setState] = useState<'open' | 'closed'>('closed');
  const vp = useViewport();

  useEffect(() => {
    if (kind && anchor) {
      setShown({ kind, anchor });
      setState('open');
      return;
    }
    setState('closed');
    const t = window.setTimeout(() => setShown(null), 160);
    return () => window.clearTimeout(t);
  }, [kind, anchor]);

  if (!shown) return null;
  const a = shown.anchor;
  const vw = vp.w;
  const vh = vp.h;
  const w = CARD_W[shown.kind];
  const cx = a.left + a.width / 2;
  const left = Math.max(8, Math.min(vw - w - 8, cx - w / 2));
  const ox = Math.max(20, Math.min(w - 20, cx - left));
  const bottom = Math.max(10, vh - a.top + 10);
  const maxH = Math.max(160, Math.min(620, vh - bottom - 10));

  return (
    <IconStyleContext.Provider value="line">
      <div
        key={shown.kind}
        className="player-card"
        data-state={state}
        role="dialog"
        aria-label={tr(LABEL_KEY[shown.kind])}
        style={{ left, bottom, width: w, maxHeight: maxH, '--ox': `${ox}px` } as React.CSSProperties}
        onPointerDown={(e) => e.stopPropagation()}
      >
        {shown.kind === 'speed' && <SpeedCard ctl={ctl} />}
        {shown.kind === 'subtitle' && <TrackCard ctl={ctl} kind="sub" maxH={maxH} onClose={onClose} />}
        {shown.kind === 'audio' && <TrackCard ctl={ctl} kind="audio" maxH={maxH} onClose={onClose} />}
        {shown.kind === 'picture' && <PicturePanel ctl={ctl} maxH={maxH} />}
        {shown.kind === 'aspect' && <AspectPanel ctl={ctl} maxH={maxH} />}
        {shown.kind === 'chapters' && <ChaptersPanel ctl={ctl} maxH={maxH} />}
        {shown.kind === 'info' && <InfoPanel ctl={ctl} maxH={maxH} />}
        {shown.kind === 'enhance' && <EnhancePanel ctl={ctl} maxH={maxH} />}
        {shown.kind === 'danmaku' && <DanmakuCard maxH={maxH} />}
        {shown.kind === 'playlist' && <PlaylistCard maxH={maxH} playing={ctl.snap.playing} />}
        {shown.kind === 'channels' && <ChannelsCard ctl={ctl} maxH={maxH} />}
      </div>
    </IconStyleContext.Provider>
  );
};

/* ---------- Speed ---------- */

/** One of a few, as pills in a trough. */
const Pills = <T extends string | number>({ label, value, options, onChange, wide }: { label: string; wide?: boolean; value: T; options: { value: T; label: React.ReactNode }[]; onChange: (v: T) => void }) => (
  <div className={`flex shrink-0 rounded-full p-[3px] ${wide ? 'w-full' : ''}`} style={{ background: 'rgba(255,255,255,0.07)' }} role="radiogroup" aria-label={label}>
    {options.map((o) => {
      const on = o.value === value;
      return (
        <button
          key={String(o.value)}
          type="button"
          role="radio"
          aria-checked={on}
          onClick={() => !on && onChange(o.value)}
          className={`ease-ui flex h-7 items-center justify-center rounded-full text-[12px] font-medium whitespace-nowrap ${wide ? 'flex-1 px-1' : 'px-2.5'}`}
          style={{ background: on ? 'var(--accent)' : 'transparent', color: on ? 'var(--accent-fg)' : 'rgba(255,255,255,0.75)', fontVariantNumeric: 'tabular-nums' }}
        >
          {o.label}
        </button>
      );
    })}
  </div>
);

const CardLine: React.FC<{ label: string; note?: string; children: React.ReactNode }> = ({ label, note, children }) => (
  <div className="mt-3 flex min-h-[34px] items-center justify-between gap-3 px-0.5">
    <span className="t-xs min-w-0 font-semibold tracking-[0.03em] text-white/50">
      {label}
      {note && <span className="t-num mt-0.5 block truncate font-medium text-white/80">{note}</span>}
    </span>
    {children}
  </div>
);

const SLEEP_MINUTES = [15, 30, 60];

/** A-B 循环 and 定时关闭. */
const LoopAndSleep: React.FC<{ ctl: PlayerController }> = ({ ctl }) => {
  const tr = useT();
  const s = ctl.snap;
  const step = s.loopA < 0 ? tr('player.loop.setFrom') : s.loopB < 0 ? tr('player.loop.setTo') : tr('player.loop.clear');
  const note = s.loopA < 0 ? undefined : `${fmtTime(s.loopA)} – ${s.loopB < 0 ? '' : fmtTime(s.loopB)}`;
  // The choice isn't kept by the player, only when it stops.
  const [minutes, setMinutes] = useState(0);
  const at = s.sleepAt ?? 0;
  const value = s.sleepEnd ? -1 : at ? minutes || SLEEP_MINUTES.find((m) => (at - Date.now()) / 60_000 <= m) || 60 : 0;
  const clock = at ? new Date(at).toLocaleTimeString([], { hour: '2-digit', minute: '2-digit', hour12: false }) : '';
  return (
    <>
      {!s.live && s.duration > 0 && (
        <CardLine label={tr('player.loop.title')} note={note}>
          <button type="button" onClick={() => ctl.loopStep()} className="ease-ui h-[34px] rounded-full px-3.5 text-[12px] font-medium" style={{ background: s.loopA >= 0 ? 'var(--accent)' : 'rgba(255,255,255,0.07)', color: s.loopA >= 0 ? 'var(--accent-fg)' : 'rgba(255,255,255,0.85)' }}>
            {step}
          </button>
        </CardLine>
      )}
      <div className="mt-3 space-y-2 px-0.5">
        <div className="t-xs flex items-center justify-between font-semibold tracking-[0.03em] text-white/50">
          {tr('player.sleep.title')}
          {at > 0 && <span className="t-num font-medium text-white/80">{tr('player.sleep.at', { time: clock })}</span>}
        </div>
        <Pills
          wide
          label={tr('player.sleep.title')}
          value={value}
          onChange={(m) => {
            setMinutes(Math.max(0, m));
            ctl.setSleep(m);
          }}
          options={[{ value: 0, label: tr('common.off') }, ...SLEEP_MINUTES.map((m) => ({ value: m, label: tr('player.sleep.minutes', { min: m }) })), ...(s.live ? [] : [{ value: -1, label: tr('player.sleep.end') }])]}
        />
      </div>
    </>
  );
};

const SpeedCard: React.FC<{ ctl: PlayerController }> = ({ ctl }) => {
  const tr = useT();
  const speed = ctl.snap.speed || 1;
  const toSlider = (s: number) => Math.round(((s - SPEED_MIN) / (SPEED_MAX - SPEED_MIN)) * 1000);
  const fromSlider = (v: number) => Math.round((SPEED_MIN + (v / 1000) * (SPEED_MAX - SPEED_MIN)) * 20) / 20;
  return (
    <div className="p-3.5">
      <div className="flex items-baseline justify-between px-0.5">
        <span className="t-xs font-semibold tracking-[0.03em] text-white/50">{tr('player.cards.speed')}</span>
        <span className="text-[22px] font-semibold tracking-[-0.01em]" style={{ fontVariantNumeric: 'tabular-nums' }}>
          {fmtSpeed(speed)}
        </span>
      </div>
      <div className="mt-3 grid grid-cols-4 gap-1">
        {SPEED_PRESETS.map((s) => {
          const on = Math.abs(s - speed) < 0.001;
          return (
            <button
              key={s}
              type="button"
              onClick={() => ctl.setSpeed(s)}
              className="ease-ui h-8 rounded-[9px] text-[12px] font-semibold"
              style={{
                background: on ? 'var(--accent)' : 'rgba(255,255,255,0.07)',
                color: on ? 'var(--accent-fg)' : 'rgba(255,255,255,0.85)',
                fontVariantNumeric: 'tabular-nums',
              }}
            >
              {s}
            </button>
          );
        })}
      </div>
      <div className="mt-3 flex items-center gap-2.5 px-0.5">
        <span className="text-[11px] text-white/40">{SPEED_MIN}</span>
        <FlatSlider ariaLabel={tr('player.cards.speed')} value={toSlider(speed)} max={1000} onChange={(v) => ctl.setSpeed(fromSlider(v))} className="flex-1" />
        <span className="text-[11px] text-white/40">{SPEED_MAX}</span>
      </div>
      {/* Direction: a two-way switch that says which way the film runs. */}
      <div className="mt-3.5 flex items-center justify-between gap-3 px-0.5">
        <span className="t-xs font-semibold tracking-[0.03em] text-white/50">{tr('player.speedCard.direction')}</span>
        <div className="flex rounded-full p-[3px]" style={{ background: 'rgba(255,255,255,0.07)' }} role="radiogroup" aria-label={tr('player.speedCard.direction')}>
          {([false, true] as const).map((rev) => {
            const on = Boolean(ctl.snap.reverse) === rev;
            return (
              <button
                key={String(rev)}
                type="button"
                role="radio"
                aria-checked={on}
                onClick={() => !on && ctl.setReverse(rev)}
                className="ease-ui flex h-7 items-center gap-1.5 rounded-full px-3 text-[12px] font-medium"
                style={{ background: on ? 'var(--accent)' : 'transparent', color: on ? 'var(--accent-fg)' : 'rgba(255,255,255,0.75)' }}
              >
                <span style={{ display: 'inline-flex', transform: rev ? 'scaleX(-1)' : undefined }}>
                  <Glyph name="play" size={11} strokeWidth={2.2} />
                </span>
                {rev ? tr('player.speedCard.reverse') : tr('player.speedCard.forward')}
              </button>
            );
          })}
        </div>
      </div>
      {ctl.kind === 'mpv' && <LoopAndSleep ctl={ctl} />}
      <div className="mt-2.5 flex items-center justify-end px-0.5">
        <button
          type="button"
          disabled={speed === 1 && !ctl.snap.reverse}
          onClick={() => {
            ctl.setSpeed(1);
            if (ctl.snap.reverse) ctl.setReverse(false);
          }}
          className="ease-ui rounded-full px-2.5 py-1 text-[12px] font-medium text-white/80 hover:bg-white/10 disabled:opacity-30"
        >
          {tr('player.speedCard.resetNormal')}
        </button>
      </div>
    </div>
  );
};

/* ---------- Subtitles / audio ---------- */

const Delay: React.FC<{ ms: number; onChange: (ms: number) => void; label: string }> = ({ ms, onChange, label }) => {
  const tr = useT();
  const sec = `${ms > 0 ? '+' : ''}${(ms / 1000).toFixed(1)}`;
  return (
    <div className="flex items-center gap-1.5">
      <span className="t-xs mr-1 text-white/55">{label}</span>
      <IconButton glyph="minus" label={tr('player.delay.earlier')} size="xs" onClick={() => onChange(ms - 100)} />
      <button
        type="button"
        onClick={() => onChange(0)}
        data-tip={ms !== 0 ? tr('player.delay.clickToReset') : undefined}
        className="min-w-[58px] rounded-md px-1 text-center text-[12px] font-medium text-white/90"
        style={{ fontVariantNumeric: 'tabular-nums' }}
      >
        {tr('player.delay.seconds', { sec })}
      </button>
      <IconButton glyph="plus" label={tr('player.delay.later')} size="xs" onClick={() => onChange(ms + 100)} />
    </div>
  );
};

/** The tracks of a kind; its second level (style, output) opens in place. */
const TrackCard: React.FC<{ ctl: PlayerController; kind: 'sub' | 'audio'; maxH: number; onClose: () => void }> = ({ ctl, kind, maxH }) => {
  const tr = useT();
  const [more, setMore] = useState(false);
  const [translate, setTranslate] = useState(false);
  const [sync, setSync] = useState(false);
  const [speech, setSpeech] = useState(false);
  const [online, setOnline] = useState(false);
  // The extensions' entries are there once they are installed and on.
  const { list: exts } = useExtensions();
  const has = (id: string) => Boolean(exts?.some((x) => x.id === id && x.installed && x.enabled));
  const s = ctl.snap;
  const tracks: MpvTrack[] = s.tracks.filter((t) => t.type === kind);
  const current = kind === 'sub' ? s.subId : s.audioId;
  const isSub = kind === 'sub';
  // 实时生成字幕 translates its own, and its lines are in time.
  const heard = isSub && tracks.some((t) => t.id === current && t.made === 'speech');
  if (online)
    return (
      <div key="online" className="card-page" data-dir="in">
        <OnlineSubsPanel maxH={maxH} onBack={() => setOnline(false)} />
      </div>
    );
  if (speech)
    return (
      <div key="speech" className="card-page" data-dir="in">
        <SpeechPanel maxH={maxH} onBack={() => setSpeech(false)} />
      </div>
    );
  if (sync)
    return (
      <div key="sync" className="card-page" data-dir="in">
        <SubSyncPanel maxH={maxH} onBack={() => setSync(false)} />
      </div>
    );
  if (translate)
    return (
      <div key="translate" className="card-page" data-dir="in">
        <SubTranslatePanel maxH={maxH} onBack={() => setTranslate(false)} />
      </div>
    );
  if (more)
    return (
      <div key="more" className="card-page" data-dir="in">
        {isSub ? <SubtitleStylePanel ctl={ctl} maxH={maxH} onBack={() => setMore(false)} /> : <AudioOutputPanel ctl={ctl} maxH={maxH} onBack={() => setMore(false)} />}
      </div>
    );
  return (
    <div key="list" className="card-page flex flex-col" data-dir="back" style={{ maxHeight: maxH }}>
      <div className="flex h-12 shrink-0 items-center justify-between pr-2 pl-4">
        <span className="t-base font-semibold text-white">{isSub ? tr('player.cards.subtitle') : tr('player.cards.audio')}</span>
        <button type="button" onClick={() => setMore(true)} className="ease-ui flex items-center gap-1 rounded-full px-2.5 py-1 text-[12px] font-medium text-white/70 hover:bg-white/10 hover:text-white">
          {isSub ? tr('player.tracksCard.subStyleAndDual') : tr('player.tracksCard.audioOutputAndPass')}
          <Glyph name="chevron-right" size={12} strokeWidth={2} />
        </button>
      </div>
      <div className="scroll-area min-h-0 flex-1 space-y-0.5 px-1.5" style={{ scrollbarGutter: 'auto' }}>
        {isSub && <ChoiceRow on={current <= 0} title={tr('player.tracksCard.disableSub')} onClick={() => ctl.setTrack('sub', 0)} />}
        {tracks.map((t) => (
          <ChoiceRow key={t.id} on={current === t.id} title={trackName(t)} meta={trackMeta(t)} onClick={() => ctl.setTrack(kind, t.id)} />
        ))}
        {tracks.length === 0 && <div className="t-xs px-3 py-3 text-white/45">{isSub ? tr('player.tracksCard.noEmbeddedSub') : tr('player.tracksCard.noAudio')}</div>}
      </div>
      {!isSub && ctl.kind === 'mpv' && !s.audio && (
        <div className="flex shrink-0 items-center justify-between gap-3 px-4 pt-2" data-off={s.audioPassthrough || undefined}>
          <span className="min-w-0">
            <span className="t-base block font-medium text-white">{tr('player.leveling.title')}</span>
            <span className="t-xs block text-white/45">{tr(s.audioPassthrough ? 'player.leveling.passthrough' : 'player.leveling.hint')}</span>
          </span>
          <Pills
            label={tr('player.leveling.title')}
            value={s.leveling}
            onChange={ctl.setLeveling}
            options={[
              { value: '', label: tr('common.off') },
              { value: 'on', label: tr('player.leveling.on') },
              { value: 'strong', label: tr('player.leveling.strong') },
            ]}
          />
        </div>
      )}
      {isSub && ctl.kind === 'mpv' && !s.live && !s.discMenuMode && (
        <div className="shrink-0 px-1.5 pt-1">
          <button type="button" className="card-row" onClick={() => setOnline(true)}>
            <span className="t-base min-w-0 flex-1 truncate font-medium text-white">{tr('onlineSubs.title')}</span>
            <span className="flex h-5 w-5 shrink-0 items-center justify-center text-white/55">
              <Glyph name="chevron-right" size={13} strokeWidth={2} />
            </span>
          </button>
        </div>
      )}
      {isSub && has(SPEECH_ID) && ctl.kind === 'mpv' && !s.live && !s.audio && !s.discMenuMode && (
        <div className="shrink-0 px-1.5">
          <button type="button" className="card-row" onClick={() => setSpeech(true)}>
            <span className="t-base min-w-0 flex-1 truncate font-medium text-white">{tr('speech.title')}</span>
            <span className="flex h-5 w-5 shrink-0 items-center justify-center text-white/55">
              <Glyph name="chevron-right" size={13} strokeWidth={2} />
            </span>
          </button>
        </div>
      )}
      {isSub && !heard && has(SUBSYNC_ID) && ctl.kind === 'mpv' && !s.live && !s.discMenuMode && tracks.some((t) => !t.image) && (
        <div className="shrink-0 px-1.5">
          <button type="button" className="card-row" onClick={() => setSync(true)}>
            <span className="t-base min-w-0 flex-1 truncate font-medium text-white">{tr('subSync.title')}</span>
            <span className="flex h-5 w-5 shrink-0 items-center justify-center text-white/55">
              <Glyph name="chevron-right" size={13} strokeWidth={2} />
            </span>
          </button>
        </div>
      )}
      {isSub && !heard && has(SUBTRANS_ID) && ctl.kind === 'mpv' && tracks.some((t) => !t.image) && (
        <div className="shrink-0 px-1.5">
          <button type="button" className="card-row" onClick={() => setTranslate(true)}>
            <span className="t-base min-w-0 flex-1 truncate font-medium text-white">{tr('subTrans.title')}</span>
            <span className="flex h-5 w-5 shrink-0 items-center justify-center text-white/55">
              <Glyph name="chevron-right" size={13} strokeWidth={2} />
            </span>
          </button>
        </div>
      )}
      <div className="mt-1 flex h-12 shrink-0 items-center justify-between px-3" style={{ boxShadow: 'inset 0 0.5px 0 rgba(255,255,255,0.08)' }}>
        {isSub ? (
          <Delay label={tr('player.delay.label')} ms={s.subDelayMs} onChange={ctl.setSubDelay} />
        ) : (
          <Delay label={tr('player.delay.label')} ms={s.audioDelayMs} onChange={(ms) => ctl.setAudioOptions(s.audioDevice, s.audioPassthrough, ms)} />
        )}
        {isSub && ctl.kind === 'mpv' && <IconButton icon="folder-open" label={tr('player.tracksCard.loadExternalSub')} size="sm" onClick={ctl.addSubtitle} />}
      </div>
    </div>
  );
};

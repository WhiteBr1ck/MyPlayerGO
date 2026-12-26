import React, { useCallback, useEffect, useLayoutEffect, useMemo, useRef, useState } from 'react';
import { IconButton } from '../ui/Primitives';
import { Glyph, Icon, IconStyleContext, type IconName } from '../icons/Icon';
import { TooltipLayer, useTipTracking, type TipRect } from '../ui/Tooltip';
import { FlatSlider, Scrubber, fmtNetSpeed, fmtTime } from './Scrubber';
import { PlayerCard, SPEED_MAX, SPEED_MIN, fmtSpeed } from './PlayerCards';
import { BusySpinner, ScrubBubble } from './PopupLayerView';
import { setStatsOpen, splashFormat, statsOpen, usePopupSender, useStatsOpen, type BusyState, type CardKind, type PopupMessage, type ScrubPreview } from './popupLayer';
import { currentTime, useTicker, type PlayerController } from './usePlayer';
import { desktopBridge, hasModKey, isLinux, isMacOS, modKbd } from '../../lib/bridge';
import { actionForEvent, actionForSpec, mouseSpec, primaryKbd, wheelPixels, wheelSpec } from '../../lib/shortcuts';
import { featuresFromSnapshot } from '../../lib/features';
import { useLogo } from '../../lib/logo';
import { FeatureBadges } from '../FeatureBadges';
import { StatsOverlay } from './StatsOverlay';
import { DanmakuLayer } from './DanmakuLayer';
import { danmakuShows, useDanmaku } from './danmaku';
import { HdrSplash, hdrKind } from './HdrSplash';
import { analysisOn, setHdrAnalysis } from './hdrAnalysis';
import { enhanceActive, useEnhance, useEnhanceSync } from './EnhancePanel';
import { pluginShaders, usePlugins } from '../../lib/plugins';
import { extList, extState, HDR_ID, useExtensions } from './playerExt';
import { MusicStage } from './MusicStage';
import { lyricsMissing } from './lyrics';
import { SongHeart } from './SongHeart';
import { usePictureView } from './pictureView';
import { useScreenLight } from './screenLight';
import { usePlaylist } from '../../lib/playlist';
import { LiveBar, handleLiveKey, switchChannel } from './LiveBar';
import { TicketCue } from '../ticket/TicketCue';
import { cueHitAt, driveCue, useCue, useCueMaker, useCueRects } from '../ticket/cueState';
import { SkipButton } from './SkipButton';
import { driveSkip, pillHitAt, pillPoke, pillSkip, usePill, usePillRect, useSkipInfo } from './skipState';
import { t, useT } from '../../i18n';
import { FLOAT_SEL, ISLAND_STRIDE, islandAlpha, islandPump, pushIsland, touchesFloat } from './islandBlur';
import { usePlayerGlass } from '../../lib/blurPref';

export type ChromeSurface = 'window' | 'overlay' | 'sim' | 'unified';

const SYSTEM_GLASS = typeof window !== 'undefined' && new URLSearchParams(window.location.search).get('glass') === '1';

/** The shortcuts that mean something for a picture. */
const PICTURE_ACTIONS = new Set(['fullscreen', 'nextFile', 'prevFile', 'screenshot', 'panelInfo', 'panelPlaylist', 'statsOverlay', 'onTop', 'close']);
/** A notch of the wheel, or a press of + and −, in powers of two. */
const ZOOM_STEP = 0.4;

/** Wayland lets no window ask to stay above the others. */
const canStayOnTop = !isLinux();

/** The windowed player's top bar; the caption buttons sit in it. */
const TOP_H = 50;

interface Feedback {
  icon?: IconName;
  text: string;
  big?: boolean;
  seq: number;
}

function plain(r: DOMRect): TipRect {
  return { left: r.left, top: r.top, width: r.width, height: r.height, right: r.right, bottom: r.bottom };
}

/** The network speed, kept in the toolbar (left of the speed) when the
 * user pins it; more readouts go there too. */
const NetSpeedReadout: React.FC<{ ctl: PlayerController }> = ({ ctl }) => {
  const tr = useT();
  const ref = useRef<HTMLSpanElement | null>(null);
  useTicker(() => {
    if (ref.current) ref.current.textContent = fmtNetSpeed(ctl.live().netSpeed);
  });
  return (
    <span className="app-no-drag flex h-[34px] shrink-0 items-center gap-1.5 px-3 text-[12px] font-medium text-white/80" data-tip={tr('player.netSpeed')} style={{ fontVariantNumeric: 'tabular-nums' }}>
      <Icon name="download" size={13} still color="currentColor" />
      <span ref={ref} className="min-w-[62px]">{fmtNetSpeed(ctl.live().netSpeed)}</span>
    </span>
  );
};

/** 仅在边缘显示: the slack around the bars' zones (px), and how long the
 * bars stay after the pointer leaves them (ms). */
const EDGE_MARGIN = 24;
const EDGE_GRACE = 400;

/** The middle of the bottom bar: the chapter, or a moment's feedback. */
const HintLine: React.FC<{ text: string; icon?: IconName; seq: number; dim?: boolean }> = ({ text, icon, seq, dim }) => (
  <div className="pointer-events-none flex min-w-0 flex-1 items-center justify-center overflow-hidden px-2">
    <span key={seq} className="tip-text t-xs flex min-w-0 items-center gap-2 whitespace-nowrap" style={{ color: dim ? 'rgba(255,255,255,0.5)' : 'rgba(255,255,255,0.92)', fontWeight: 500 }}>
      {icon && <Icon name={icon} size={14} still color="currentColor" />}
      <span className="truncate">{text}</span>
    </span>
  </div>
);

/** The button of a menu (data-card lets the keyboard open it). */
const MenuButton: React.FC<{ kind: CardKind; icon: IconName; label: string; kbd?: string; open: boolean; lit?: boolean; onToggle: (kind: CardKind, el: HTMLElement) => void }> = ({ kind, icon, label, kbd, open, lit, onToggle }) => (
  <IconButton icon={icon} label={label} kbd={kbd} data-card={kind} on={open || lit} onClick={(e) => onToggle(kind, e.currentTarget)} />
);

export const PlayerChrome: React.FC<{
  ctl: PlayerController;
  surface: ChromeSurface;
  video?: React.ReactNode;
  onInsets?: (top: number, right: number, bottom: number, left: number) => void;
}> = ({ ctl, surface, video, onInsets }) => {
  const tr = useT();
  const s = ctl.snap;
  const [logoUrl, logoFailed] = useLogo(s.logoUrl);
  const fullscreen = ctl.win.fullscreen;
  const transitioning = Boolean(ctl.win.transitioning);
  // Overlay layout: the desktop overlay window, or unified/simulator in full screen.
  const overlayLayout = surface === 'overlay' || ((surface === 'sim' || surface === 'unified') && fullscreen);
  const desktopWin = surface === 'window' || surface === 'unified';
  // The desktop window's bars float things over the native picture through
  // the popup layer (another window); everywhere else they draw in place.
  const remote = surface === 'window';
  // 画质增强: the player window hands the kept setup to each new mpv.
  useEnhanceSync(desktopWin ? ctl : { kind: 'sim', snap: ctl.snap });
  // The extension list (HDR 分析 and 画面增强 depend on theirs), kept live.
  useExtensions();
  const pluginLit = pluginShaders(usePlugins()).some((x) => x.shader.on);
  const enhanceLit = enhanceActive(useEnhance()) || pluginLit;
  const [card, setCard] = useState<{ kind: CardKind; anchor: TipRect } | null>(() => {
    if (surface !== 'sim') return null;
    const k = new URLSearchParams(window.location.search).get('tab') as CardKind | null;
    return k ? { kind: k, anchor: { left: window.innerWidth - 240, right: window.innerWidth - 200, top: window.innerHeight - 50, bottom: window.innerHeight - 16, width: 40, height: 34 } } : null;
  });
  const [preview, setPreview] = useState<ScrubPreview | null>(null);
  const [feedback, setFeedback] = useState<Feedback | null>(null);
  const [visible, setVisible] = useState(true);
  const [volDrag, setVolDrag] = useState<number | null>(null);
  const idleTimer = useRef<number>(0);
  const fbTimer = useRef<number>(0);
  const volTimer = useRef<number>(0);
  const hoveringChrome = useRef(false);
  const bottomRef = useRef<HTMLDivElement | null>(null);
  const fbSeq = useRef(0);
  const ctlRef = useRef(ctl);
  ctlRef.current = ctl;
  // A length in seconds, or -1: to the adjacent keyframe.
  const fwd = ctl.prefs.seekForwardSec === -1 ? -1 : Math.max(1, ctl.prefs.seekForwardSec);
  const back = ctl.prefs.seekBackSec === -1 ? -1 : Math.max(1, ctl.prefs.seekBackSec);
  const fwdLabel = fwd === -1 ? tr('player.nextKeyframe') : tr('player.seekForward', { sec: fwd });
  const backLabel = back === -1 ? tr('player.prevKeyframe') : tr('player.seekBack', { sec: back });

  /* ---------- Popup layer (desktop window) ---------- */
  const origin = useCallback(() => ({ x: 0, y: TOP_H }), []);
  const statsRect = useRef<{ panel: TipRect | null; close: TipRect | null }>({ panel: null, close: null });
  /** The statistics panel's part under a click, when the popup layer let it
   * through to this page: 'close' (its close button, with some slack), 'panel', or ''. */
  const statsHit = (cx: number, cy: number): '' | 'panel' | 'close' => {
    const { panel, close } = statsRect.current;
    if (!remote || !statsOpen() || !panel) return '';
    const o = origin();
    const x = cx - o.x;
    const y = cy - o.y;
    const inR = (r: TipRect, pad: number) => x >= r.left - pad && x <= r.right + pad && y >= r.top - pad && y <= r.bottom + pad;
    if (close && inR(close, 6)) return 'close';
    return inR(panel, 0) ? 'panel' : '';
  };
  const onPopupMessage = useCallback((m: PopupMessage) => {
    if (m.type === 'stats-rect') statsRect.current = { panel: m.panel, close: m.close };
    else if (m.type === 'card-closed') setCard(null);
    else if (m.type === 'key') window.dispatchEvent(new KeyboardEvent('keydown', { key: m.key, code: m.code, shiftKey: m.shiftKey, ctrlKey: m.ctrlKey, altKey: m.altKey, metaKey: m.metaKey, cancelable: true }));
  }, []);
  const popup = usePopupSender(remote, origin, onPopupMessage);
  // A card belongs to the layout it opened in: entering or leaving full
  // screen closes it.
  const fsSeen = useRef(fullscreen);
  useEffect(() => {
    if (fsSeen.current === fullscreen) return;
    fsSeen.current = fullscreen;
    setCard(null);
  }, [fullscreen]);
  const remoteTip = useTipTracking(remote, 'remote');
  useEffect(() => {
    if (remote) popup.tip(remoteTip);
  }, [remote, remoteTip, popup]);
  useEffect(() => {
    if (remote) popup.card(card);
  }, [remote, card, popup]);

  /* ---------- Busy: loading, buffering, a seek that takes a while ---------- */
  const [slowSeek, setSlowSeek] = useState(false);
  useEffect(() => {
    if (!s.seeking) {
      setSlowSeek(false);
      return;
    }
    const t = window.setTimeout(() => setSlowSeek(true), 350);
    return () => window.clearTimeout(t);
  }, [s.seeking]);
  // A picture is there in a moment, over the one before it: only a slow one says so.
  const [slowPicture, setSlowPicture] = useState(false);
  const pictureComing = Boolean(s.image) && s.loading;
  useEffect(() => {
    if (!pictureComing) return setSlowPicture(false);
    const t = window.setTimeout(() => setSlowPicture(true), 450);
    return () => window.clearTimeout(t);
  }, [pictureComing, s.path]);
  const [busyNet, setBusyNet] = useState('');
  const busyOn = !s.error && s.running && (s.image ? slowPicture : !s.loading && (s.buffering || slowSeek));
  useTicker(() => {
    if (!busyOn) return;
    const n = ctl.live().netSpeed;
    setBusyNet(n > 0 ? fmtNetSpeed(n) : '');
  }, busyOn);
  // Switching a subtitle or audio track makes mpv read the last few seconds
  // again for the new track (a short wait on a disc over the network): say
  // so rather than "buffering".
  const trackSwitch = useRef<{ sub: number; audio: number; path: string; at: number; kind: 'sub' | 'audio' }>({ sub: s.subId, audio: s.audioId, path: s.path, at: 0, kind: 'sub' });
  {
    const ts = trackSwitch.current;
    if (ts.path !== s.path) Object.assign(ts, { sub: s.subId, audio: s.audioId, path: s.path, at: 0 });
    else if (ts.sub !== s.subId || ts.audio !== s.audioId) {
      Object.assign(ts, { kind: ts.sub !== s.subId ? 'sub' : 'audio', sub: s.subId, audio: s.audioId, at: performance.now() });
    }
  }
  const switching = trackSwitch.current.at > 0 && performance.now() - trackSwitch.current.at < 8000;
  const busy: BusyState = useMemo(
    () => ({
      on: busyOn,
      label: s.buffering
        ? switching
          ? tr('player.loadingTrack', { what: tr(trackSwitch.current.kind === 'sub' ? 'player.cards.subtitle' : 'player.cards.audio') })
          : busyNet
            ? tr('player.bufferingNet', { speed: busyNet })
            : tr('player.buffering')
        : '',
    }),
    [busyOn, s.buffering, busyNet, switching, tr],
  );
  useEffect(() => {
    if (remote) popup.busy(busy);
  }, [remote, busy, popup]);
  // The statistics panel: drawn by this page full screen, by the popup
  // layer (kept shown, mouse pass-through) while windowed.
  const statsOn = useStatsOpen();
  const popupRef = useRef(popup);
  popupRef.current = popup;
  useEffect(() => {
    if (remote) popupRef.current.stats(statsOn);
  }, [remote, statsOn]);
  // The HDR format mark, drawn by the popup layer while windowed: keep the
  // layer up while it plays (once per film, again for a Dolby Vision or
  // HDR10+ upgrade, as HdrSplash itself does).
  const splash = splashFormat(s, ctl.prefs.hdrSplash !== false && !s.image);
  const splashKind = hdrKind(splash);
  const splashSeen = useRef({ key: '', kind: null as string | null });
  useEffect(() => {
    if (!remote || !splashKind) return;
    const seen = splashSeen.current;
    const fresh = seen.key !== s.path;
    const upgrade = !fresh && seen.kind !== splashKind && (splashKind === 'dv' || splashKind === 'hdr10plus');
    splashSeen.current = { key: s.path, kind: splashKind };
    if (!fresh && !upgrade) return;
    popupRef.current.splash(true);
    const t = window.setTimeout(() => popupRef.current.splash(false), 3800);
    return () => {
      window.clearTimeout(t);
      popupRef.current.splash(false);
    };
  }, [remote, splashKind, s.path]);
  // 生成观影票根 as the film reaches its end: this page (the player
  // window) decides when and makes the pass; the popup layer (windowed) or
  // the full-screen controls draw the prompt, which keeps the layer up
  // (passive, the prompt's own hot rect takes the mouse) only while it shows.
  const cueDriver = surface !== 'overlay';
  // The playhead moves outside React (the clock): check on the shared ticker.
  useTicker(() => driveCue(ctlRef.current.snap, currentTime(ctlRef.current)), cueDriver);
  useCueMaker(cueDriver);
  useCueRects(remote);
  const cueOn = useCue(s.path).on;
  useEffect(() => {
    if (remote) popupRef.current.ticket(cueOn);
  }, [remote, cueOn]);
  // 跳过片头/片尾 (episodes): this page follows the playhead (shows the
  // pill, or skips by itself); the popup layer or the full-screen controls
  // draw the pill, which keeps the layer up (passive, the pill's own hot
  // rect takes the mouse) only while it shows.
  const skipInfo = useSkipInfo(s.path, ctl);
  useTicker(() => driveSkip(ctlRef.current), cueDriver && skipInfo.episode);
  usePillRect(remote);
  const skipOn = usePill(s.path).on;
  useEffect(() => {
    if (remote) popupRef.current.skip(skipOn);
  }, [remote, skipOn]);
  // 弹幕: drawn by the layer over the picture, which stays up for them.
  const dm = useDanmaku();
  const dmRef = useRef(dm);
  // Wheel shortcuts accumulate pixel deltas so a trackpad's many small events
  // (and their momentum tail) trigger one action per step, not per event.
  const wheelAccum = useRef(0);
  const wheelDir = useRef(0);
  const wheelLastEvent = useRef(0);
  const wheelLastStep = useRef(0);
  dmRef.current = dm;
  const dmOn = danmakuShows(dm, s.path);
  useEffect(() => {
    if (remote) popupRef.current.danmaku(dmOn);
  }, [remote, dmOn]);

  // Scrub preview frames: asked for a moment after the pointer settles; the
  // last frame stays in the bubble until the next one arrives.
  const [previewsOn, setPreviewsOn] = useState(false);
  useEffect(() => {
    if (ctl.kind !== 'mpv' || !s.path || s.loading) return;
    void desktopBridge.playerPreviewEnabled().then(setPreviewsOn).catch(() => {});
  }, [ctl.kind, s.path, s.loading]);
  const thumbState = useRef<{ timer: number; want: number; near: number; last: ScrubPreview | null; thumb?: string }>({ timer: 0, want: -1, near: -1, last: null });
  const aspect = s.videoWidth > 0 && s.videoHeight > 0 ? s.videoWidth / s.videoHeight : 16 / 9;
  const sendPreview = useCallback(
    (p: ScrubPreview | null) => {
      if (remote) popup.scrub(p);
      else setPreview(p);
    },
    [remote, popup],
  );
  const onPreview = useCallback(
    (p: ScrubPreview | null) => {
      const st = thumbState.current;
      window.clearTimeout(st.timer);
      if (!p) {
        st.last = null;
        st.want = -1;
        sendPreview(null);
        return;
      }
      const full: ScrubPreview = { ...p, previews: previewsOn, aspect, thumb: st.thumb };
      st.last = full;
      sendPreview(full);
      if (!previewsOn) return;
      // A frame made ahead of time near this spot shows at once; the exact
      // one replaces it when the pointer rests.
      const nearKey = Math.round(p.time / 4);
      if (nearKey !== st.near) {
        st.near = nearKey;
        const asked = p.time;
        void desktopBridge
          .playerThumbnailNear(asked)
          .then((url) => {
            if (!url || !st.last || st.want === asked || Math.abs(st.last.time - asked) > 30) return;
            if (st.thumb && st.want >= 0 && Math.abs(st.want - st.last.time) < Math.abs(asked - st.last.time)) return;
            st.thumb = url;
            sendPreview({ ...st.last, thumb: url });
          })
          .catch(() => {});
      }
      st.timer = window.setTimeout(() => {
        const want = p.time;
        st.want = want;
        void desktopBridge
          .playerThumbnail(want)
          .then((url) => {
            if (!url || st.want !== want || !st.last) return;
            st.thumb = url;
            sendPreview({ ...st.last, thumb: url });
          })
          .catch(() => {});
      }, 45);
    },
    [sendPreview, previewsOn, aspect],
  );
  useEffect(() => {
    thumbState.current.thumb = undefined;
  }, [s.path]);

  const flash = useCallback((text: string, icon?: IconName, big = false) => {
    fbSeq.current += 1;
    setFeedback({ text, icon, big, seq: fbSeq.current });
    window.clearTimeout(fbTimer.current);
    fbTimer.current = window.setTimeout(() => setFeedback(null), 1300);
  }, []);

  /* ---------- Resume notice ---------- */
  const resumedFor = useRef('');
  useEffect(() => {
    const key = `${s.mediaId}|${s.path}`;
    if (!s.loading && s.running && s.startSec > 5 && resumedFor.current !== key) {
      resumedFor.current = key;
      // Only right after it resumed (not when the full-screen page mounts later).
      if (Math.abs(ctl.clock.now() - s.startSec) > 8) return;
      fbSeq.current += 1;
      setFeedback({ text: t('player.resumedFrom', { time: fmtTime(s.startSec) }), icon: 'history', seq: fbSeq.current });
      window.clearTimeout(fbTimer.current);
      fbTimer.current = window.setTimeout(() => setFeedback(null), 4200);
    }
  }, [s.loading, s.running, s.startSec, s.mediaId, s.path]);

  /* ---------- A disc that wanted its menu plays directly (蓝光菜单 missing or off) ---------- */
  const discNoticeFor = useRef('');
  useEffect(() => {
    const key = `${s.path}|${s.discNotice ?? ''}`;
    if (!s.discNotice || !s.running || discNoticeFor.current === key) return;
    discNoticeFor.current = key;
    // Only as the disc starts (not when the full-screen page mounts later).
    if (!s.loading && ctl.clock.now() - s.startSec > 8) return;
    fbSeq.current += 1;
    setFeedback({ text: s.discNotice, icon: 'disc', seq: fbSeq.current });
    window.clearTimeout(fbTimer.current);
    fbTimer.current = window.setTimeout(() => setFeedback(null), 5200);
  }, [s.discNotice, s.running, s.loading, s.path, s.startSec]);

  /* ---------- A line from Go (a plugin's shader that was switched off) ---------- */
  const noticeSeq = useRef(0);
  useEffect(() => {
    const n = s.notice;
    if (!n || noticeSeq.current >= n.seq) return;
    noticeSeq.current = n.seq;
    // Not an old one, when the full-screen page mounts later.
    if (Date.now() - n.seq > 6000) return;
    fbSeq.current += 1;
    setFeedback({ text: n.text, icon: 'circle-alert', seq: fbSeq.current });
    window.clearTimeout(fbTimer.current);
    fbTimer.current = window.setTimeout(() => setFeedback(null), 5200);
  }, [s.notice]);

  /* ---------- A disc's feature handed from its menu to direct playback ---------- */
  useEffect(() => {
    if (s.discHandoff) flash(t('player.discHandoff'), 'disc');
  }, [s.discHandoff, flash]);


  /* ---------- Auto-hide (overlay) ---------- */
  // 全屏时隐藏播放器界面: N seconds after the pointer stops, never, or
  // 'edge': only while the pointer is near the top or bottom edge.
  // edgeShown: the pointer at an edge brought the bars up (leaving it hides
  // them after EDGE_GRACE), not a key or entering full screen (a flash).
  const edgeShown = useRef(false);
  const edgeLeaving = useRef(false);
  // 仅在边缘显示 keeps the bars away from the middle, not the pointer: it
  // shows while it moves there and hides 2 s after it stops.
  const [cursorAwake, setCursorAwake] = useState(false);
  const cursorTimer = useRef(0);
  const wakeCursor = () => {
    setCursorAwake(true);
    window.clearTimeout(cursorTimer.current);
    cursorTimer.current = window.setTimeout(() => setCursorAwake(false), 2000);
  };
  useEffect(() => () => window.clearTimeout(cursorTimer.current), []);
  const poke = useCallback(() => {
    edgeShown.current = false;
    edgeLeaving.current = false;
    setVisible(true);
    window.clearTimeout(idleTimer.current);
    const mode = ctlRef.current.prefs.hideChrome ?? '3';
    if (mode === 'never') return;
    idleTimer.current = window.setTimeout(
      () => {
        if (!hoveringChrome.current) setVisible(false);
      },
      mode === 'edge' ? 3000 : (Number(mode) || 3) * 1000,
    );
  }, []);
  useEffect(() => {
    if (!overlayLayout) {
      setVisible(true);
      return;
    }
    poke();
    return () => window.clearTimeout(idleTimer.current);
  }, [overlayLayout, poke, fullscreen, ctl.prefs.hideChrome]);
  // The edge zones: the top bar's height and the bottom bar's (layout
  // boxes, so the hidden bars' slide doesn't move them) plus EDGE_MARGIN.
  const inEdge = (y: number) => {
    const top = rootRef.current?.querySelector<HTMLElement>('.fs-title')?.closest<HTMLElement>('.chrome-fade');
    const bottom = bottomRef.current;
    const topEdge = (top ? top.offsetTop + top.offsetHeight : 96) + EDGE_MARGIN;
    const bottomEdge = (bottom ? bottom.offsetTop : window.innerHeight - 150) - EDGE_MARGIN;
    return y <= topEdge || y >= bottomEdge;
  };
  const leaveEdge = () => {
    if (!edgeShown.current || edgeLeaving.current) return;
    edgeLeaving.current = true;
    window.clearTimeout(idleTimer.current);
    idleTimer.current = window.setTimeout(() => {
      edgeLeaving.current = false;
      if (hoveringChrome.current) return;
      edgeShown.current = false;
      setVisible(false);
    }, EDGE_GRACE);
  };
  // In a disc's menu the pointer picks the menu's buttons: only near the
  // top or bottom edge does it bring the bars up.
  const pokeFromPointer = (e: React.PointerEvent) => {
    if (ctlRef.current.prefs.hideChrome === 'edge') {
      wakeCursor();
      if (!inEdge(e.clientY)) return leaveEdge();
      edgeShown.current = true;
      edgeLeaving.current = false;
      window.clearTimeout(idleTimer.current);
      setVisible(true);
      return;
    }
    if (ctlRef.current.snap.discMenuActive && e.clientY > 96 && e.clientY < window.innerHeight - 150) return;
    poke();
  };
  // The pointer left the window (another screen): as leaving an edge.
  const onRootPointerLeave = () => {
    if (ctlRef.current.prefs.hideChrome === 'edge') leaveEdge();
  };
  const chromeShown = !overlayLayout || visible || (!s.playing && !s.discMenuActive) || card !== null || s.loading || Boolean(s.error);
  useEffect(() => {
    if (!chromeShown) setCard(null);
  }, [chromeShown]);

  /* ---------- Blur under the islands (full screen + unified windowed) ---------- */
  // The picture is a native surface, out of reach of any page blur: mpv blurs
  // the spots under floating cards/islands itself (a shader), told where they
  // are in video-surface coordinates (whole window in full screen, inset
  // video box between the top and bottom bars when windowed on macOS).
  const rootRef = useRef<HTMLDivElement | null>(null);
  const videoBoxRef = useRef<HTMLDivElement | null>(null);
  const blur = useRef({ level: 0, timer: 0, rects: [] as number[], title: [] as number[], floats: 0, key: '' });
  const glass = usePlayerGlass(Boolean(ctl.prefs.glass) && !s.image);
  // On the Mac the page lies over the picture in one window, and a recent
  // system (glass=1, playerPage in Go) blurs what is under an element
  // (backdrop-filter) in step with its own animation. mpv's blur is redrawn
  // only with a new frame of the film: at 24 a second it trailed behind the
  // cards.
  const nativeBlur = glass && surface === 'unified' && SYSTEM_GLASS && ctl.kind === 'mpv';
  const overPicture = (surface === 'overlay' || surface === 'unified') && ctl.kind === 'mpv';
  const islandBlurOn = glass && overPicture && !nativeBlur && !transitioning;
  const padsOnly = overPicture && (nativeBlur || !glass);
  useEffect(() => {
    if (!islandBlurOn) return;
    const b = blur.current;
    // Full screen blurs bars, title, and floats (fading with the bars);
    // unified windowed mode blurs only floating cards/overlays over the video.
    const windowedUnified = !overlayLayout;
    const target = windowedUnified ? 1 : chromeShown || cueOn || skipOn || statsOn ? 1 : 0;
    const measure = () => {
      const root = rootRef.current;
      if (!root) return;
      if (windowedUnified && s.audio) {
        b.rects = [];
        b.title = [];
        return;
      }
      let ox = 0;
      let oy = 0;
      let W = window.innerWidth;
      let H = window.innerHeight;
      if (windowedUnified) {
        const vr = videoBoxRef.current?.getBoundingClientRect();
        if (!vr || vr.width < 2 || vr.height < 2) {
          b.rects = [];
          b.title = [];
          return;
        }
        ox = vr.left;
        oy = vr.top;
        W = vr.width;
        H = vr.height;
      }
      if (W < 2 || H < 2) return;
      const rects: number[] = [];
      // What floats (a card, the statistics panel, the 生成观影票根 and
      // 跳过片头 prompts) first, each as strong as it is shown (a card
      // fading in takes its blur with it); then full-screen bar islands.
      root.querySelectorAll<HTMLElement>(FLOAT_SEL).forEach((el) => pushIsland(rects, el, W, H, islandAlpha(el), ox, oy));
      // HDR 分析's panels make room for the islands, not for these.
      b.floats = rects.length / ISLAND_STRIDE;
      if (windowedUnified) {
        b.rects = rects;
        b.title = [];
        return;
      }
      // The islands fade with their bars. When everything goes the level
      // fades it all (the islands stay full until then); when something
      // floating stays (statistics, a prompt) the islands fade by
      // themselves, as their bars do.
      const fading = target === 0;
      root.querySelectorAll<HTMLElement>('.pod.glass').forEach((el) => {
        const bar = el.closest<HTMLElement>('.chrome-fade');
        pushIsland(rects, el, W, H, fading || !bar ? 1 : islandAlpha(bar), ox, oy);
      });
      b.rects = rects;
      const t = root.querySelector<HTMLElement>('.fs-title')?.getBoundingClientRect();
      b.title = (chromeShown || fading) && t && t.width > 2 ? [t.left / W, t.top / H, t.width / W, t.height / H, 0.07] : [];
    };
    const push = (level: number) => {
      const hasAny = b.rects.length > 0 || b.title.length > 0;
      const hide = level <= 0 || !hasAny;
      const key = hide ? 'hide' : `${level}|${b.floats}|${b.rects.map((v) => v.toFixed(4)).join(',')}|${b.title.join(',')}`;
      if (key === b.key) return;
      b.key = key;
      b.level = windowedUnified ? (hide ? 0 : 1) : level;
      void desktopBridge.mpvSetIslandBlur(hide ? { mode: 'hide' } : { mode: 'show', rects: b.rects, title: b.title, level, floats: b.floats }).catch(() => {});
    };
    b.key = '';
    measure();
    window.clearInterval(b.timer);
    if (windowedUnified) {
      push(1);
    } else {
      // Fade to the target along the bars' own ease-out curve (they fade
      // fast at first). The blur is drawn by mpv a frame or two after it is
      // asked, so going out it runs ahead (220 ms against the bars' 300):
      // it used to trail them linearly and left a blurred patch behind.
      const from = b.level;
      const dur = target < from ? 220 : 300;
      const t0 = performance.now();
      if (from === target) push(target);
      else
        b.timer = window.setInterval(() => {
          const t = Math.min(1, (performance.now() - t0) / dur);
          const e = 1 - Math.pow(1 - t, 3);
          push(t >= 1 ? target : Math.round((from + (target - from) * e) * 100) / 100);
          if (t >= 1) window.clearInterval(b.timer);
        }, 30);
    }
    // While something floating pops in or out (it mounts after this effect
    // ran), follow it frame by frame: where it is and how far it has faded.
    const pump = islandPump((final) => {
      if (final) b.key = '';
      measure();
      if (windowedUnified) push(1);
      else if (b.level > 0) push(b.level);
    });
    const ro = new ResizeObserver(() => pump.kick(80));
    if (rootRef.current) ro.observe(rootRef.current);
    if (videoBoxRef.current) ro.observe(videoBoxRef.current);
    if (bottomRef.current) ro.observe(bottomRef.current);
    const watchFloats = () => rootRef.current?.querySelectorAll<HTMLElement>(FLOAT_SEL).forEach((el) => ro.observe(el));
    watchFloats();
    const mo = new MutationObserver((recs) => {
      if (!touchesFloat(recs)) return;
      watchFloats();
      pump.kick();
    });
    if (rootRef.current) mo.observe(rootRef.current, { subtree: true, childList: true, attributes: true, attributeFilter: ['data-state', 'style'] });
    const onWinResize = () => pump.kick(80);
    window.addEventListener('resize', onWinResize);
    pump.kick(300);
    return () => {
      window.clearInterval(b.timer);
      pump.stop();
      ro.disconnect();
      mo.disconnect();
      window.removeEventListener('resize', onWinResize);
    };
  }, [islandBlurOn, overlayLayout, chromeShown, s.audio, s.chapters.length, ctl.netSpeedPinned, logoUrl, s.title, card, statsOn, cueOn, skipOn]);
  useEffect(() => {
    if (!islandBlurOn) return;
    const b = blur.current;
    return () => {
      b.level = 0;
      void desktopBridge.mpvSetIslandBlur({ mode: 'off' }).catch(() => {});
    };
  }, [islandBlurOn]);
  // mpv still has to know where the full-screen bars are: HDR 分析's panels
  // keep clear of them. Level 0: it blurs nothing.
  useEffect(() => {
    if (!padsOnly || transitioning) return;
    if (!overlayLayout || s.audio || s.image) {
      void desktopBridge.mpvSetIslandBlur({ mode: 'off' }).catch(() => {});
      return;
    }
    let lastKey = '';
    const sendPads = () => {
      const root = rootRef.current;
      const W = window.innerWidth;
      const H = window.innerHeight;
      if (!root || W < 2 || H < 2) return;
      const rects: number[] = [];
      root.querySelectorAll<HTMLElement>('.pod.glass').forEach((el) => pushIsland(rects, el, W, H, 1));
      const t = root.querySelector<HTMLElement>('.fs-title')?.getBoundingClientRect();
      const title = t && t.width > 2 ? [t.left / W, t.top / H, t.width / W, t.height / H, 0.07] : [];
      const key = `${rects.map((v) => v.toFixed(4)).join(',')}|${title.map((v) => v.toFixed(4)).join(',')}`;
      if (key === lastKey) return;
      lastKey = key;
      void desktopBridge.mpvSetIslandBlur({ mode: 'show', rects, title, level: 0, floats: 0 }).catch(() => {});
    };
    const raf = requestAnimationFrame(sendPads);
    const ro = new ResizeObserver(sendPads);
    if (rootRef.current) ro.observe(rootRef.current);
    if (bottomRef.current) ro.observe(bottomRef.current);
    window.addEventListener('resize', sendPads);
    return () => {
      cancelAnimationFrame(raf);
      ro.disconnect();
      window.removeEventListener('resize', sendPads);
    };
  }, [padsOnly, transitioning, overlayLayout, s.audio, s.image, s.chapters.length, ctl.netSpeedPinned, logoUrl, s.title]);
  useEffect(() => {
    if (!padsOnly) return;
    return () => {
      void desktopBridge.mpvSetIslandBlur({ mode: 'off' }).catch(() => {});
    };
  }, [padsOnly]);
  /* ---------- Insets for the native picture (window) ---------- */
  const lastInsets = useRef('');
  const reportInsets = useCallback(() => {
    if (!desktopWin || overlayLayout || transitioning || !onInsets) return;
    if (surface === 'unified' && videoBoxRef.current) {
      const vr = videoBoxRef.current.getBoundingClientRect();
      const dpr = window.devicePixelRatio || 1;
      const snap = (v: number) => Math.max(0, Math.round(v * dpr) / dpr);
      const top = snap(vr.top);
      const left = snap(vr.left);
      const right = snap(window.innerWidth - vr.right);
      const bottom = snap(window.innerHeight - vr.bottom);
      const key = `${top},${right},${bottom},${left}`;
      if (key === lastInsets.current) return;
      lastInsets.current = key;
      onInsets(top, right, bottom, left);
      return;
    }
    const bottom = bottomRef.current?.offsetHeight ?? 0;
    const key = `${TOP_H},${bottom}`;
    if (key === lastInsets.current) return;
    lastInsets.current = key;
    onInsets(TOP_H, 0, bottom, 0);
  }, [desktopWin, surface, overlayLayout, transitioning, onInsets]);
  useLayoutEffect(() => {
    if (overlayLayout) lastInsets.current = '';
    else reportInsets();
  });
  useEffect(() => {
    if (!desktopWin || overlayLayout) return;
    const ro = new ResizeObserver(() => reportInsets());
    if (bottomRef.current) ro.observe(bottomRef.current);
    return () => ro.disconnect();
  }, [desktopWin, overlayLayout, reportInsets]);

  /* ---------- Actions with feedback ---------- */
  const actions = useMemo(
    () => ({
      togglePause: () => {
        const c = ctlRef.current;
        c.togglePause();
        flash(c.snap.playing ? t('player.paused') : t('common.play'), c.snap.playing ? 'pause' : 'play', true);
      },
      seekBy: (d: number) => {
        ctlRef.current.seekBy(d);
        flash(d > 0 ? t('player.seekForward', { sec: Math.abs(d) }) : t('player.seekBack', { sec: Math.abs(d) }), d > 0 ? 'fast-forward' : 'rewind', true);
      },
      /** A jump by the user's step: seconds, or the adjacent keyframe. */
      step: (dir: 1 | -1, times = 1) => {
        const c = ctlRef.current;
        const raw = dir > 0 ? c.prefs.seekForwardSec : c.prefs.seekBackSec;
        if (raw === -1) {
          c.seekKeyframe(dir);
          flash(dir > 0 ? t('player.nextKeyframe') : t('player.prevKeyframe'), dir > 0 ? 'fast-forward' : 'rewind', true);
          return;
        }
        const d = dir * Math.max(1, raw) * times;
        c.seekBy(d);
        flash(d > 0 ? t('player.seekForward', { sec: Math.abs(d) }) : t('player.seekBack', { sec: Math.abs(d) }), d > 0 ? 'fast-forward' : 'rewind', true);
      },
      volumeBy: (d: number) => {
        const c = ctlRef.current;
        const v = Math.max(0, Math.min(150, Math.round((c.snap.muted ? 0 : c.snap.volume) + d)));
        c.setVolume(v);
        flash(t('player.volumePct', { pct: v }), v === 0 ? 'volume-off' : 'volume');
      },
      toggleMute: () => {
        const c = ctlRef.current;
        c.toggleMute();
        flash(c.snap.muted ? t('player.volumePct', { pct: Math.round(c.snap.volume) }) : t('player.muted'), c.snap.muted ? 'volume' : 'volume-off');
      },
      speed: (next: number) => {
        ctlRef.current.setSpeed(next);
        flash(t('player.speedLabel', { speed: fmtSpeed(next) }), 'gauge');
      },
      fullscreen: () => {
        setCard(null);
        ctlRef.current.windowAction('fullscreen');
      },
      chapter: (dir: 1 | -1) => {
        const c = ctlRef.current;
        const chs = c.snap.chapters;
        if (!chs.length) return;
        const cur = currentTime(c);
        let i = chs.findIndex((ch, idx) => ch.time <= cur && (idx === chs.length - 1 || chs[idx + 1].time > cur));
        if (dir === -1 && i >= 0 && cur - chs[i].time > 3) i += 1;
        const target = Math.max(0, Math.min(chs.length - 1, i + dir));
        c.setChapter(target);
        flash(chs[target].title || t('player.chapterN', { n: target + 1 }), dir > 0 ? 'skip-forward' : 'skip-back');
      },
      screenshot: async () => {
        try {
          const r = await ctlRef.current.screenshot();
          if (r.cancelled) {
            if (r.copied) flash(t('player.shotCopied'), 'camera');
            return;
          }
          const rel = r.path ? r.path.split(/[\\/]/).slice(-2).join('\\') : '';
          flash(r.path ? (r.copied ? t('player.shotSavedCopied', { path: rel }) : t('player.shotSaved', { path: rel })) : t('player.shotCopied'), 'camera');
        } catch (e) {
          flash(e instanceof Error ? e.message : t('player.shotFailed'), 'circle-alert');
        }
      },
    }),
    [flash],
  );

  const toggleCard = useCallback((kind: CardKind, el: HTMLElement) => {
    setCard((cur) => (cur?.kind === kind ? null : { kind, anchor: plain(el.getBoundingClientRect()) }));
  }, []);
  /** Opens a menu from the keyboard, out of its button. */
  const toggleCardByKey = useCallback(
    (kind: CardKind) => {
      const el = document.querySelector<HTMLElement>(`[data-card="${kind}"]`);
      if (el) toggleCard(kind, el);
    },
    [toggleCard],
  );

  /* ---------- A picture (看图) ---------- */
  const pictureBox = useCallback(() => (overlayLayout ? rootRef.current : videoBoxRef.current)?.getBoundingClientRect() ?? null, [overlayLayout]);
  // The desktop's player window and its full-screen page: whichever is used.
  const pic = usePictureView(ctl, pictureBox, Boolean(s.image) && ctl.kind === 'mpv' && !transitioning && (surface !== 'window' || !fullscreen));
  const picRef = useRef(pic);
  picRef.current = pic;
  const screen = useScreenLight(Boolean(s.image) && ctl.kind === 'mpv' && ctl.prefs.pictureDisplay !== false && (surface !== 'window' || !fullscreen));
  const list = usePlaylist();
  const listRef = useRef(list);
  listRef.current = list;
  const nextPicture = useCallback(
    (dir: 1 | -1) => {
      const l = listRef.current;
      if (l && !(dir > 0 ? l.hasNext : l.hasPrev)) return flash(t(dir > 0 ? 'player.picture.last' : 'player.picture.first'), 'image');
      void desktopBridge.playlistStep(dir).catch(() => {});
    },
    [flash],
  );
  /** The keys of a picture; the rest falls through to the shortcuts that fit one. */
  const pictureKey = (e: KeyboardEvent): boolean => {
    if (e.ctrlKey || e.altKey || e.metaKey) return false;
    const p = picRef.current;
    const l = listRef.current;
    switch (e.key) {
      case 'ArrowRight': case 'PageDown': case ' ': nextPicture(1); return true;
      case 'ArrowLeft': case 'PageUp': case 'Backspace': nextPicture(-1); return true;
      case 'Home': case 'End': {
        const to = e.key === 'Home' ? 0 : (l?.items.length ?? 0) - 1;
        if (l && to >= 0 && to !== l.current) void desktopBridge.playlistPlay(to, false).catch(() => {});
        return true;
      }
      case 'ArrowUp': case '+': case '=': p.zoomBy(ZOOM_STEP); return true;
      case 'ArrowDown': case '-': case '_': p.zoomBy(-ZOOM_STEP); return true;
      case '0': p.reset(); return true;
      case '1': p.actual(); return true;
      case 'r': p.turn(1); return true;
      case 'R': p.turn(-1); return true;
      default: return false;
    }
  };

  /* ---------- Shared action dispatch (keyboard and wheel bindings) ---------- */
  const runAction = useCallback(
    (act: string | undefined): boolean => {
      if (!act) return false;
      const c = ctlRef.current;
      if (c.snap.image && !PICTURE_ACTIONS.has(act)) return false;
      switch (act) {
        case 'playPause': actions.togglePause(); return true;
        case 'seekForward': actions.step(1); return true;
        case 'seekBack': actions.step(-1); return true;
        case 'seekForwardFast': actions.step(1, 3); return true;
        case 'seekBackFast': actions.step(-1, 3); return true;
        case 'volumeUp': actions.volumeBy(5); return true;
        case 'volumeDown': actions.volumeBy(-5); return true;
        case 'mute': actions.toggleMute(); return true;
        case 'fullscreen': actions.fullscreen(); return true;
        case 'speedUp': actions.speed(Math.min(SPEED_MAX, Math.round((c.snap.speed + 0.25) * 100) / 100)); return true;
        case 'speedDown': actions.speed(Math.max(SPEED_MIN, Math.round((c.snap.speed - 0.25) * 100) / 100)); return true;
        case 'speedReset':
          if (c.snap.speed === 1) return false;
          actions.speed(1);
          return true;
        case 'frameForward':
        case 'frameBack':
          if (c.snap.live || c.snap.audio || c.kind !== 'mpv') return false;
          void desktopBridge.mpvFrameStep(act === 'frameBack').catch(() => {});
          return true;
        case 'onTop':
          if (!canStayOnTop || c.win.fullscreen) return false;
          flash(t(c.win.onTop ? 'player.onTopOff' : 'player.onTop'), 'pin');
          c.windowAction('ontop');
          return true;
        case 'loopAB':
          if (c.snap.live || !(c.snap.duration > 0)) return false;
          flash(c.loopStep(), 'repeat');
          return true;
        case 'chapterNext': actions.chapter(1); return true;
        case 'chapterPrev': actions.chapter(-1); return true;
        case 'nextFile':
          if (c.snap.live) return false;
          void desktopBridge.playlistStep(1).catch(() => {});
          return true;
        case 'prevFile':
          if (c.snap.live) return false;
          void desktopBridge.playlistStep(-1).catch(() => {});
          return true;
        case 'screenshot': void actions.screenshot(); return true;
        case 'panelSubtitle': toggleCardByKey('subtitle'); return true;
        case 'panelAudio': toggleCardByKey('audio'); return true;
        case 'panelDanmaku': {
          if (c.snap.live || c.snap.audio) return false;
          // Without a server there is nothing to switch: the card asks for one.
          const d = dmRef.current;
          if (d && (d.server || d.file)) {
            flash(t(d.on ? 'danmaku.flashOff' : 'danmaku.flashOn'), 'message');
            void desktopBridge.danmakuSetOn(!d.on).catch(() => {});
          } else toggleCardByKey('danmaku');
          return true;
        }
        case 'statsOverlay': setStatsOpen(!statsOpen()); return true;
        case 'panelInfo': toggleCardByKey('info'); return true;
        case 'panelChapters': toggleCardByKey(c.snap.live ? 'channels' : 'chapters'); return true;
        case 'hdrAnalysis': {
          const on = !analysisOn(c.snap);
          // Without its extension (or with an outdated one) the card offers it instead.
          const st = extState(extList(), HDR_ID);
          const off = extList()?.find((x) => x.id === HDR_ID)?.enabled === false;
          if (on && (st === 'missing' || st === 'outdated' || off)) toggleCardByKey('picture');
          else {
            setHdrAnalysis(c, on);
            flash(on ? t('player.hdrAnalysisOn') : t('player.hdrAnalysisOff'));
          }
          return true;
        }
        case 'panelPicture': toggleCardByKey('picture'); return true;
        case 'panelAspect': toggleCardByKey('aspect'); return true;
        case 'panelPlaylist':
          if (c.snap.live) return false;
          toggleCardByKey('playlist');
          return true;
        case 'close': c.windowAction('close'); return true;
        case 'jumpStart':
          c.seek(0);
          flash(t('detail.fromStart'), 'rewind');
          return true;
        case 'jumpEnd':
          if (!(c.snap.duration > 0)) return false;
          c.seek(c.snap.duration - 3);
          return true;
        default:
          return false;
      }
    },
    [actions, flash, t, toggleCardByKey],
  );

  /* ---------- Mouse buttons (middle / side buttons bound as shortcuts) ---------- */
  useEffect(() => {
    const runMouse = (e: MouseEvent) => {
      const spec = mouseSpec(e);
      if (!spec) return;
      const el = e.target as HTMLElement | null;
      if (el?.closest('input, select, textarea, button, [data-card]')) return;
      const c = ctlRef.current;
      if (c.snap.discMenuActive) return;
      const act = actionForSpec(c.prefs.playerKeys, spec);
      if (!act || !runAction(act)) return;
      e.preventDefault();
      e.stopPropagation();
      if (overlayLayout) poke();
    };
    const stopAux = (e: MouseEvent) => {
      if (!mouseSpec(e)) return;
      const act = actionForSpec(ctlRef.current.prefs.playerKeys, mouseSpec(e));
      if (!act) return;
      e.preventDefault();
      e.stopPropagation();
    };
    window.addEventListener('mousedown', runMouse, true);
    window.addEventListener('auxclick', stopAux, true);
    return () => {
      window.removeEventListener('mousedown', runMouse, true);
      window.removeEventListener('auxclick', stopAux, true);
    };
  }, [runAction, overlayLayout, poke]);

  /* ---------- Keyboard ---------- */
  useEffect(() => {
    const onKey = (e: KeyboardEvent) => {
      const el = e.target as HTMLElement;
      if (el.tagName === 'INPUT' && (el as HTMLInputElement).type !== 'range') return;
      if (el.tagName === 'SELECT' || el.tagName === 'TEXTAREA') return;
      const c = ctlRef.current;
      const k = e.key;
      const mod = hasModKey(e);
      const act = actionForEvent(c.prefs.playerKeys, e);
      // On macOS, Cmd is the platform's: only a bound shortcut (or the disc
      // menu's Cmd+M / Cmd+P) gets through.
      if (isMacOS() && e.metaKey && !act && !['m', 'M', 'p', 'P'].includes(k)) return;
      let handled = true;
      if (c.snap.discMenuActive && !card) {
        if (k === 'ArrowUp') c.discNav('up');
        else if (k === 'ArrowDown') c.discNav('down');
        else if (k === 'ArrowLeft') c.discNav('left');
        else if (k === 'ArrowRight') c.discNav('right');
        else if (k === 'Enter' || k === ' ') c.discNav('select');
        else if (k === 'Backspace') c.discNav('prev');
        else if (k === 'Escape') {
          if (c.win.fullscreen) c.windowAction('exit-fullscreen');
          else c.discNav('prev');
        } else if (act === 'fullscreen' || act === 'close') runAction(act);
        else if ((k === 'm' || k === 'M') && mod) {
          c.discNav('menu');
          flash(t('player.blurayMainMenu'), 'disc');
        } else if ((k === 'p' || k === 'P') && mod) c.discNav('popup');
        else handled = false;
        // The keys drive the disc's menu: the player's bars stay hidden.
        if (handled) e.preventDefault();
        return;
      }
      // A live channel: PgUp / PgDn and digits switch channels, no seeking.
      if (c.snap.live && handleLiveKey(e, c, flash)) {
        e.preventDefault();
        if (overlayLayout) poke();
        return;
      }
      if (c.snap.image && pictureKey(e)) {
        e.preventDefault();
        if (overlayLayout) poke();
        return;
      }
      // S skips while the 跳过片头/片尾 pill shows (else it opens the subtitles).
      if ((k === 's' || k === 'S') && !e.ctrlKey && !e.altKey && !e.metaKey && pillSkip(c, c.snap.path)) {
        e.preventDefault();
        if (overlayLayout) poke();
        return;
      }
      if (k === 'MediaPlayPause' && !c.snap.image) actions.togglePause();
      else if ((k === 'm' || k === 'M') && mod && (c.snap.discMenuMode || c.snap.hasBlurayMenu)) {
        if (c.snap.discMenuMode) {
          c.discNav('menu');
          flash(t('player.blurayMainMenu'), 'disc');
        } else {
          c.openBlurayMenu();
          flash(t('player.backToDiscMenu'), 'disc');
        }
      } else if ((k === 'p' || k === 'P') && mod && c.snap.discMenuMode) {
        c.discNav('popup');
        flash(t('player.popupMenu'), 'list');
      } else if (runAction(act)) {
        // a key of the user's or a default one (lib/shortcuts)
      } else if ((k === 'Enter' && e.altKey) || (k === 'Enter' && el.tagName !== 'BUTTON')) actions.fullscreen();
      else if (k === 'Escape') {
        if (card) setCard(null);
        else if (c.win.fullscreen) c.windowAction('exit-fullscreen');
        else handled = false;
      } else if (k === 'PrintScreen') void actions.screenshot();
      else if (/^[0-9]$/.test(k) && !e.ctrlKey && !e.metaKey && c.snap.duration > 0) {
        c.seek((Number(k) / 10) * c.snap.duration);
        flash(t('player.jumpPct', { pct: `${k}0` }), 'fast-forward');
      } else handled = false;
      if (handled) {
        e.preventDefault();
        if (overlayLayout) poke();
      }
    };
    window.addEventListener('keydown', onKey);
    return () => window.removeEventListener('keydown', onKey);
  }, [actions, card, overlayLayout, poke, flash, toggleCardByKey, runAction]);

  /* ---------- Pointer over the picture (mpv's mouse) ---------- */
  // Double click: full screen and back. Right click: pause. A single click
  // only dismisses what is open, so a double click never pauses by accident.
  // The click count is measured here rather than read from the event, so a
  // click forwarded by the host counts the same as the browser's own.
  const lastClick = useRef({ t: 0, x: 0, y: 0 });
  const suppressClickUntil = useRef(0);
  const lastNavMove = useRef(0);
  const pictureNorm = (e: React.MouseEvent | React.PointerEvent) => {
    const r = (e.currentTarget as HTMLElement).getBoundingClientRect();
    if (r.width <= 0 || r.height <= 0) return { x: 0.5, y: 0.5 };
    return { x: Math.max(0, Math.min(1, (e.clientX - r.left) / r.width)), y: Math.max(0, Math.min(1, (e.clientY - r.top) / r.height)) };
  };
  const onPicturePointerMove = (e: React.PointerEvent) => {
    // Inside an intro/outro the 跳过 pill comes back for a few seconds.
    if (skipInfo.episode) pillPoke(ctlRef.current);
    if (!ctlRef.current.snap.discMenuActive || card) return;
    const now = performance.now();
    if (now - lastNavMove.current < 48) return;
    lastNavMove.current = now;
    const { x, y } = pictureNorm(e);
    ctlRef.current.discNav('mouse-move', x, y);
  };
  /** A picture larger than the window is moved in it, not the window. */
  const [dragging, setDragging] = useState(false);
  const dragPicture = (e: React.PointerEvent) => {
    let x = e.clientX;
    let y = e.clientY;
    let far = false;
    const onMove = (ev: PointerEvent) => {
      if (!far && Math.hypot(ev.clientX - x, ev.clientY - y) < 4) return;
      if (!far) setDragging(true);
      far = true;
      picRef.current.drag(ev.clientX - x, ev.clientY - y);
      x = ev.clientX;
      y = ev.clientY;
    };
    const done = () => {
      window.removeEventListener('pointermove', onMove);
      window.removeEventListener('pointerup', done);
      window.removeEventListener('pointercancel', done);
      if (far) suppressClickUntil.current = performance.now() + 350;
      setDragging(false);
    };
    try {
      e.currentTarget.setPointerCapture(e.pointerId);
    } catch {
      /* a click forwarded by the host has no live pointer */
    }
    window.addEventListener('pointermove', onMove);
    window.addEventListener('pointerup', done);
    window.addEventListener('pointercancel', done);
  };
  const onPicturePointerDown = (e: React.PointerEvent) => {
    if (ctlRef.current.snap.discMenuActive) return;
    if (statsHit(e.clientX, e.clientY)) return;
    // The popup layer's 生成观影票根 prompt, when the layer let a click through.
    if (remote && cueHitAt(ctlRef.current.snap.path, e.clientX - origin().x, e.clientY - origin().y, false)) return;
    // The popup layer's 跳过 pill, likewise.
    if (remote && pillHitAt(ctlRef.current, e.clientX - origin().x, e.clientY - origin().y, false)) return;
    if (ctlRef.current.snap.image && picRef.current.loose && e.button === 0) return dragPicture(e);
    if (!desktopWin || fullscreen || e.button !== 0 || card) return;
    const x0 = e.clientX;
    const y0 = e.clientY;
    const onMove = (ev: PointerEvent) => {
      if (Math.hypot(ev.clientX - x0, ev.clientY - y0) < 5) return;
      cleanup();
      lastClick.current = { t: 0, x: 0, y: 0 };
      suppressClickUntil.current = performance.now() + 350;
      ctlRef.current.windowAction('start-drag');
    };
    const cleanup = () => {
      window.removeEventListener('pointermove', onMove);
      window.removeEventListener('pointerup', cleanup);
      window.removeEventListener('pointercancel', cleanup);
    };
    window.addEventListener('pointermove', onMove);
    window.addEventListener('pointerup', cleanup);
    window.addEventListener('pointercancel', cleanup);
  };
  const onPictureClick = (e: React.MouseEvent) => {
    if (performance.now() < suppressClickUntil.current) return;
    const st = statsHit(e.clientX, e.clientY);
    if (st) {
      if (st === 'close') setStatsOpen(false);
      return;
    }
    if (remote && cueHitAt(ctlRef.current.snap.path, e.clientX - origin().x, e.clientY - origin().y, true)) {
      lastClick.current = { t: 0, x: 0, y: 0 };
      return;
    }
    if (remote && pillHitAt(ctlRef.current, e.clientX - origin().x, e.clientY - origin().y, true)) {
      lastClick.current = { t: 0, x: 0, y: 0 };
      return;
    }
    if (ctlRef.current.snap.discMenuActive) {
      if (card) {
        setCard(null);
        return;
      }
      const { x, y } = pictureNorm(e);
      ctlRef.current.discNav('mouse-click', x, y);
      return;
    }
    const now = performance.now();
    const l = lastClick.current;
    if (now - l.t < 480 && Math.abs(e.clientX - l.x) < 8 && Math.abs(e.clientY - l.y) < 8) {
      lastClick.current = { t: 0, x: 0, y: 0 };
      actions.fullscreen();
      return;
    }
    lastClick.current = { t: now, x: e.clientX, y: e.clientY };
    if (card) setCard(null);
  };
  const onPictureContext = (e: React.MouseEvent) => {
    e.preventDefault();
    setCard(null);
    if (ctlRef.current.snap.image) picRef.current.toggle(e.clientX, e.clientY);
    else actions.togglePause();
  };
  const onPictureWheel = (e: React.WheelEvent) => {
    // A wheel direction with a bound action (e.g. WheelUp → seek forward) runs
    // that action; otherwise the wheel keeps its built-in volume step.
    const act = actionForSpec(ctlRef.current.prefs.playerKeys, wheelSpec(e));
    const px = wheelPixels(e);
    if (!px) return;
    if (ctlRef.current.snap.image && !(act && PICTURE_ACTIONS.has(act))) {
      // Two fingers apart on a trackpad come as a wheel with Ctrl held, in small steps.
      picRef.current.zoomBy(-Math.max(-1, Math.min(1, (px / 100) * (e.ctrlKey ? 5 : 1))) * ZOOM_STEP, e.clientX, e.clientY);
      return;
    }
    {
      const dir = px < 0 ? -1 : 1;
      const now = performance.now();
      // A pause or a direction change starts a fresh gesture.
      if (now - wheelLastEvent.current > 250 || dir !== wheelDir.current) {
        wheelAccum.current = 0;
        wheelDir.current = dir;
      }
      wheelLastEvent.current = now;
      wheelAccum.current += Math.abs(px);
      // One step per ~50px scrolled, at most one step per 80ms; a long,
      // continuous scroll keeps stepping for as long as it lasts.
      if (wheelAccum.current < 50 || now - wheelLastStep.current < 80) return;
      wheelAccum.current = 0;
      wheelLastStep.current = now;
      if (act) {
        if (runAction(act) && overlayLayout) poke();
      } else actions.volumeBy(dir < 0 ? 5 : -5);
    }
  };

  /* ---------- Hint line content ---------- */
  const chapterTitle = s.chapter >= 0 ? s.chapters[s.chapter]?.title : '';
  let hint: { text: string; icon?: IconName; seq: number; dim?: boolean };
  if (feedback) hint = { text: feedback.text, icon: feedback.icon, seq: feedback.seq + 20000 };
  else if (s.error) hint = { text: s.error, icon: 'circle-alert', seq: -2 };
  // A disc's menu decides what follows a title (a still menu screen reads as the end).
  else if (s.eof && !s.discMenuMode) hint = { text: tr('player.eofHint'), seq: -4, dim: true };
  else if (s.reverse) hint = { text: tr('player.reversingHint'), icon: 'rewind', seq: -3, dim: true };
  else if (chapterTitle) hint = { text: chapterTitle, seq: -5 - s.chapter, dim: true };
  else hint = { text: '', seq: -6, dim: true };

  const volume = volDrag ?? (s.muted ? 0 : Math.round(s.volume));
  const volIcon: IconName = s.muted || volume === 0 ? 'volume-off' : 'volume';
  // A picture's size isn't a film's format: of its marks only HDR stays.
  const features = useMemo(() => featuresFromSnapshot(s).filter((f) => !s.image || ['dv', 'hdr10plus', 'hdr10', 'hlg'].includes(f.kind)), [s]);
  const title = s.title || tr('player.openingEllipsis');
  const tipMode = remote ? 'remote' : undefined;
  const hover = {
    onPointerEnter: () => (hoveringChrome.current = true),
    onPointerLeave: () => (hoveringChrome.current = false),
  };

  /* ---------- Bars ---------- */
  // Windowed, the 50 px bar holds one line: the title (or the film's logo,
  // kept small so it never fills the bar edge to edge) and its badges.
  // Full screen, the logo stands larger above the badges, with air around.
  const titleBlock = overlayLayout ? (
    <div className="min-w-0">
      {logoUrl ? (
        <img
          src={logoUrl}
          onError={logoFailed}
          alt={title}
          draggable={false}
          className="block object-contain object-left"
          style={{ maxHeight: 52, maxWidth: 'min(340px, 34vw)', filter: 'drop-shadow(0 2px 12px rgba(0,0,0,0.5))' }}
        />
      ) : (
        <div className="t-base truncate font-semibold text-white">{title}</div>
      )}
      {features.length > 0 && <FeatureBadges features={features} size="sm" className={`${logoUrl ? 'mt-2.5' : 'mt-1'} !flex-nowrap overflow-hidden text-white/85`} />}
    </div>
  ) : (
    <div className="flex min-w-0 items-center gap-3">
      {logoUrl ? (
        <img src={logoUrl} onError={logoFailed} alt={title} draggable={false} className="block shrink-0 object-contain object-left" style={{ maxHeight: 20, maxWidth: 'min(200px, 26vw)' }} />
      ) : (
        <div className="t-base min-w-0 truncate font-semibold text-white">{title}</div>
      )}
      {features.length > 0 && <FeatureBadges features={features} size="sm" className="min-w-0 !flex-nowrap overflow-hidden text-white/85" />}
    </div>
  );

  // Windowed: a bar above the picture with the window's caption buttons.
  // Full screen: no bar at all, only floating islands over the picture.
  const topBar = overlayLayout ? (
    <div className={`pointer-events-none relative z-20 flex shrink-0 items-start justify-between gap-3 px-4 pt-4 chrome-fade ${chromeShown && !transitioning ? '' : 'chrome-hidden-top'} ${transitioning ? 'chrome-snap' : ''}`} data-tip-mode={tipMode}>
      {nativeBlur ? (
        <div className="relative min-w-0 max-w-[min(680px,62vw)]">
          {!s.audio && <div className="fs-title-blur" aria-hidden="true" />}
          <div className="fs-title pointer-events-auto relative pt-2 pl-2" {...hover}>
            {titleBlock}
          </div>
        </div>
      ) : (
        <div className="fs-title pointer-events-auto max-w-[min(680px,62vw)] pt-2 pl-2" {...hover}>
          {titleBlock}
        </div>
      )}
    </div>
  ) : (
    <div
      className="app-drag player-bar player-bar-top relative z-20 flex shrink-0 items-center gap-3 pl-4"
      style={{
        height: TOP_H,
        paddingLeft: surface === 'unified' || (isLinux() && desktopWin) ? 'calc(var(--mygo-titlebar-inset-left, 0px) + 16px)' : undefined,
        paddingRight: isLinux() && desktopWin ? 'calc(max(4px, var(--mygo-titlebar-inset-right, 0px)) + 12px)' : surface === 'window' ? 'calc(var(--mygo-titlebar-inset-right, 138px) + 12px)' : surface === 'unified' ? 'calc(var(--mygo-titlebar-inset-right, 0px) + 12px)' : 12,
      }}
      data-tip-mode={tipMode}
      {...hover}
    >
      <div className={`player-title-fade min-w-0 flex-1 ${transitioning ? 'player-title-hidden' : ''}`}>{titleBlock}</div>
      {desktopWin && canStayOnTop && (
        <button
          type="button"
          aria-pressed={ctl.win.onTop}
          onClick={() => ctl.windowAction('ontop')}
          data-tip={tr(ctl.win.onTop ? 'player.onTopOff' : 'player.onTop')}
          data-tip-kbd={primaryKbd(ctl.prefs.playerKeys, 'onTop')}
          data-tip-side="bottom"
          aria-label={tr('player.onTop')}
          className={`player-caption-btn app-no-drag -mr-3 flex h-full w-[46px] shrink-0 items-center justify-center hover:bg-white/10 hover:text-white ${ctl.win.onTop ? 'text-white' : 'text-white/80'}`}
        >
          <span className="ease-ui flex h-7 w-7 items-center justify-center rounded-full" style={{ background: ctl.win.onTop ? 'rgba(255,255,255,0.18)' : 'transparent' }}>
            <Icon name="pin" size={16} still />
          </span>
        </button>
      )}
      {desktopWin && !s.discMenuActive && !s.image && (
        <button
          type="button"
          onClick={() => ctl.windowAction('background')}
          data-tip={tr('player.backgroundPlay')}
          data-tip-side="bottom"
          aria-label={tr('player.backgroundPlay')}
          className="player-caption-btn app-no-drag -mr-3 flex h-full w-[46px] shrink-0 items-center justify-center text-white/80 hover:bg-white/10 hover:text-white"
        >
          <Icon name="headphones" size={16} still />
        </button>
      )}
    </div>
  );

  // A menu-mode disc can report a position past its title's end (BD-J
  // seeking on its own): no timeline rather than a wrong one.
  const discTimeBad = Boolean(s.discMenuMode) && s.duration > 0 && s.timePos > s.duration + 2;
  const pod = `pod ${overlayLayout ? 'glass' : ''}`;
  const place = list?.image && list.current >= 0 && list.items.length > 1 ? `${list.current + 1} / ${list.items.length}` : '';
  /** A picture has no time and no sound: turning the pages, its size, its turn. */
  const pictureRow = (
    <div className="flex items-center gap-2">
      <div className="pointer-events-auto flex shrink-0 items-center gap-2" {...hover}>
        <div className={pod}>
          <IconButton glyph="arrow-left" label={tr('player.picture.prev')} kbd="←" size="md" disabled={list ? !list.hasPrev : true} onClick={() => nextPicture(-1)} />
          {place && <span className="t-num min-w-[68px] px-1 text-center text-[12.5px] font-medium text-white/85">{place}</span>}
          <IconButton glyph="arrow-right" label={tr('player.picture.next')} kbd="→" size="md" disabled={list ? !list.hasNext : true} onClick={() => nextPicture(1)} />
        </div>
      </div>
      <HintLine {...hint} />
      <div className="pointer-events-auto flex shrink-0 items-center gap-2" {...hover}>
        {screen && (screen.hdr ? screen.max > 0 : true) && (
          <button
            type="button"
            data-tip={tr(screen.hdr ? 'player.picture.screenTip' : 'player.picture.screenSdrTip')}
            onClick={() => toggleCardByKey('info')}
            className={`${pod} pod-readout app-no-drag`}
          >
            <span className="t-num flex h-[34px] items-center gap-1.5 px-3 text-[12px] font-medium text-white/80">
              <Icon name="sun" size={13} still color="currentColor" />
              {screen.hdr ? `${screen.max} nit` : 'SDR'}
            </span>
          </button>
        )}
        <div className={pod}>
          <IconButton icon="zoom-out" label={tr('player.picture.zoomOut')} kbd="−" disabled={pic.first} onClick={() => pic.zoomBy(-ZOOM_STEP * 1.5)} />
          <button
            type="button"
            data-tip={tr(pic.first ? 'player.picture.actual' : 'player.picture.fit')}
            data-tip-kbd={pic.first ? '1' : '0'}
            onClick={() => pic.toggle()}
            className="btn pod-btn app-no-drag t-num h-[34px] min-w-[60px] px-2 text-[12px] font-semibold text-white"
          >
            {pic.percent}%
          </button>
          <IconButton icon="zoom-in" label={tr('player.picture.zoomIn')} kbd="+" onClick={() => pic.zoomBy(ZOOM_STEP * 1.5)} />
          <IconButton icon="rotate-cw" label={tr('player.picture.turn')} kbd="R" onClick={() => pic.turn(1)} />
        </div>
        <div className={pod}>
          {s.hdrFormat && s.hdrFormat !== 'SDR' && <MenuButton kind="picture" icon="sliders" label={tr('player.cards.picture')} open={card?.kind === 'picture'} onToggle={toggleCard} />}
          <MenuButton kind="playlist" icon="playlist" label={tr('player.playlist.title')} kbd={primaryKbd(ctl.prefs.playerKeys, 'panelPlaylist')} open={card?.kind === 'playlist'} onToggle={toggleCard} />
          <MenuButton kind="info" icon="info" label={tr('player.cards.info')} kbd={primaryKbd(ctl.prefs.playerKeys, 'panelInfo')} open={card?.kind === 'info'} onToggle={toggleCard} />
        </div>
        <div className={pod}>
          <IconButton icon={fullscreen ? 'minimize' : 'maximize'} label={fullscreen ? tr('player.exitFullscreen') : tr('player.fullscreen')} kbd={primaryKbd(ctl.prefs.playerKeys, 'fullscreen')} onClick={actions.fullscreen} />
        </div>
      </div>
    </div>
  );
  const bottomBar = (
    <div
      ref={bottomRef}
      className={`relative z-20 shrink-0 px-3 pt-2 pb-3 ${overlayLayout ? `pointer-events-none chrome-fade px-4 pb-4 ${chromeShown && !transitioning ? '' : 'chrome-hidden-bottom'} ${transitioning ? 'chrome-snap' : ''}` : 'player-bar player-bar-bottom'}`}
      data-tip-mode={tipMode}
    >
      {s.image ? pictureRow : <>
      <div className={`pod scrub-pod pointer-events-auto relative ${overlayLayout ? 'glass' : ''}`} {...hover}>
        {/* In a Blu-ray menu the timeline means nothing: the menu's own
            controls take its place (the scrubber stays laid out, hidden,
            so the bar keeps its height and the picture doesn't move). */}
        <div className="flex min-w-0 flex-1" style={s.discMenuActive || discTimeBad || s.live ? { visibility: 'hidden' } : undefined} aria-hidden={s.discMenuActive || discTimeBad || s.live || undefined}>
          <Scrubber ctl={ctl} onPreview={onPreview} />
        </div>
        {/* A live channel has no timeline: the programme on now instead. */}
        {s.live && !s.discMenuActive && <LiveBar ctl={ctl} />}
        {s.discMenuActive && (
          <div className="absolute inset-0 flex items-center gap-2 pr-1.5 pl-4">
            <Icon name="disc" size={15} color="rgba(255,255,255,0.85)" still />
            <span className="t-xs shrink-0 font-semibold text-white/90">{tr('player.discMenuBarTitle')}</span>
            <span className="t-xs min-w-0 truncate text-white/45">{tr('player.discMenuBarHint')}</span>
            <span className="flex-1" />
            <button type="button" onClick={() => ctl.discNav('prev')} data-tip={tr('player.discNavPrevTip')} data-tip-kbd="Backspace" className="btn pod-btn app-no-drag h-[28px] gap-1.5 px-3 text-[12px] font-medium text-white/85">
              <Glyph name="arrow-left" size={13} strokeWidth={2} />
              {tr('common.back')}
            </button>
            <button type="button" onClick={() => ctl.discNav('menu')} data-tip={tr('player.backToDiscMenu')} data-tip-kbd={modKbd('M')} className="btn pod-btn app-no-drag h-[28px] gap-1.5 px-3 text-[12px] font-medium text-white/85">
              <Icon name="home" size={13} still />
              {tr('player.discMainMenu')}
            </button>
            {(s.discTitles?.length ?? 0) > 0 && (
              <button type="button" onClick={() => ctl.switchDiscMode(false, '')} data-tip={tr('player.discExitMenuTip')} className="btn pod-btn app-no-drag h-[28px] gap-1.5 px-3 text-[12px] font-medium text-white/85">
                <Icon name="film" size={13} still />
                {tr('menus.playDirectFeature')}
              </button>
            )}
          </div>
        )}
      </div>
      <div className="mt-2 flex items-center gap-2">
        <div className="pointer-events-auto flex shrink-0 items-center gap-2" {...hover}>
          <div className={`pod ${overlayLayout ? 'glass' : ''}`}>
            {s.live && <IconButton icon="skip-back" label={tr('iptv.player.prevChannel')} kbd="PgUp" size="md" onClick={() => switchChannel(ctl, -1, flash)} />}
            {!s.live && s.chapters.length > 1 && <IconButton icon="skip-back" label={tr('player.prevChapter')} kbd={primaryKbd(ctl.prefs.playerKeys, 'chapterPrev')} size="md" onClick={() => actions.chapter(-1)} />}
            {!s.live && <IconButton icon="rewind" label={backLabel} kbd={primaryKbd(ctl.prefs.playerKeys, 'seekBack')} size="md" onClick={() => actions.step(-1)} />}
            <IconButton icon={s.playing ? 'pause' : 'play'} label={s.playing ? tr('common.pause') : tr('common.play')} kbd={primaryKbd(ctl.prefs.playerKeys, 'playPause')} size="md" tone="accent" iconSize={18} onClick={actions.togglePause} />
            {!s.live && <IconButton icon="fast-forward" label={fwdLabel} kbd={primaryKbd(ctl.prefs.playerKeys, 'seekForward')} size="md" onClick={() => actions.step(1)} />}
            {!s.live && s.chapters.length > 1 && <IconButton icon="skip-forward" label={tr('player.nextChapter')} kbd={primaryKbd(ctl.prefs.playerKeys, 'chapterNext')} size="md" onClick={() => actions.chapter(1)} />}
            {s.live && <IconButton icon="skip-forward" label={tr('iptv.player.nextChannel')} kbd="PgDn" size="md" onClick={() => switchChannel(ctl, 1, flash)} />}
          </div>
          <div
            className={`pod vol-pod ${overlayLayout ? 'glass' : ''}`}
            onWheel={(e) => {
              e.stopPropagation();
              actions.volumeBy(e.deltaY < 0 ? 5 : -5);
            }}
          >
            <IconButton icon={volIcon} label={s.muted ? tr('player.unmute') : tr('player.mute')} kbd={primaryKbd(ctl.prefs.playerKeys, 'mute')} size="md" onClick={actions.toggleMute} />
            <FlatSlider
              ariaLabel={tr('player.volume')}
              tip={tr('player.volumePct', { pct: volume })}
              value={volume}
              max={150}
              onChange={(v) => {
                setVolDrag(v);
                ctl.setVolume(v);
                window.clearTimeout(volTimer.current);
                volTimer.current = window.setTimeout(() => setVolDrag(null), 600);
              }}
              className="w-[96px]"
            />
          </div>
        </div>

        <HintLine {...hint} />

        <div className="pointer-events-auto flex shrink-0 items-center gap-2" {...hover}>
          {ctl.netSpeedPinned && (
            <div className={`pod pod-readout ${overlayLayout ? 'glass' : ''}`}>
              <NetSpeedReadout ctl={ctl} />
            </div>
          )}
          {/* Extension island: what plug-ins and modes add to the player
              (the Blu-ray menu's controls while a menu-mode film plays). */}
          <div className={`pod ${overlayLayout ? 'glass' : ''}`}>
            {s.discMenuMode && !s.discMenuActive && (
              <>
                <IconButton icon="home" label={tr('player.discMainMenuTip')} kbd={modKbd('M')} onClick={() => ctl.discNav('menu')} />
                <IconButton icon="list" label={tr('player.discPopupMenuTip')} kbd={modKbd('P')} onClick={() => ctl.discNav('popup')} />
              </>
            )}
            {/* Direct playback of a disc (handed over from its menu, or
                opened so): the menu is reopened, straight at its top menu. */}
            {!s.discMenuMode && s.hasBlurayMenu && (
              <IconButton icon="home" label={tr('player.backToDiscMenu')} kbd={modKbd('M')} onClick={() => ctl.openBlurayMenu()} />
            )}
            <MenuButton kind="enhance" icon="sparkles" label={tr('player.cards.enhance')} open={card?.kind === 'enhance'} onToggle={toggleCard} lit={enhanceLit} />
          </div>
          <div className={`pod ${overlayLayout ? 'glass' : ''}`}>
            <button
              type="button"
              data-card="speed"
              data-tip={tr('player.cards.speed')}
              data-tip-kbd={[primaryKbd(ctl.prefs.playerKeys, 'speedDown'), primaryKbd(ctl.prefs.playerKeys, 'speedUp')].filter(Boolean).join('  ')}
              aria-expanded={card?.kind === 'speed'}
              onClick={(e) => toggleCard('speed', e.currentTarget)}
              onContextMenu={(e) => {
                e.preventDefault();
                actions.speed(1);
              }}
              className="btn pod-btn app-no-drag h-[34px] min-w-[54px] px-3"
              style={{
                background: card?.kind === 'speed' || s.speed !== 1 || s.reverse ? 'color-mix(in srgb, var(--accent) 30%, transparent)' : undefined,
                color: '#fff',
                fontSize: 12,
                fontWeight: 600,
                fontVariantNumeric: 'tabular-nums',
              }}
            >
              {s.reverse && (
                <span className="mr-1 inline-flex" style={{ transform: 'scaleX(-1)' }} aria-label={tr('player.reverseAria')}>
                  <Glyph name="play" size={10} />
                </span>
              )}
              {fmtSpeed(s.speed || 1)}
            </button>
            <MenuButton kind="subtitle" icon="subtitles" label={tr('player.cards.subtitle')} kbd={primaryKbd(ctl.prefs.playerKeys, 'panelSubtitle')} open={card?.kind === 'subtitle'} onToggle={toggleCard} />
            {!s.live && !s.audio && <MenuButton kind="danmaku" icon="message" label={tr('danmaku.title')} kbd={primaryKbd(ctl.prefs.playerKeys, 'panelDanmaku')} open={card?.kind === 'danmaku'} onToggle={toggleCard} lit={dmOn} />}
            {s.audio && (
              <IconButton
                icon={ctl.prefs.musicStyle === 'cover' ? 'disc' : 'image'}
                label={tr(ctl.prefs.musicStyle === 'cover' ? 'player.music.toRecord' : 'player.music.toCover')}
                onClick={() => ctl.setMusicStyle(ctl.prefs.musicStyle === 'cover' ? '' : 'cover')}
              />
            )}
            {s.audio && <SongHeart path={s.path} />}
            {s.audio && (
              <IconButton
                icon="lyrics"
                label={tr('player.music.lyrics')}
                on={ctl.prefs.lyrics !== false && !lyricsMissing(s.path)}
                onClick={() => {
                  const on = ctl.prefs.lyrics === false;
                  if (!on && lyricsMissing(s.path)) return flash(tr('player.music.lyricsNone'), 'lyrics');
                  ctl.setLyrics(on);
                  flash(tr(on ? 'player.music.lyricsOn' : 'player.music.lyricsOff'), 'lyrics');
                }}
              />
            )}
            <MenuButton kind="audio" icon="audio-lines" label={tr('player.cards.audio')} kbd={primaryKbd(ctl.prefs.playerKeys, 'panelAudio')} open={card?.kind === 'audio'} onToggle={toggleCard} />
          </div>
          <div className={`pod ${overlayLayout ? 'glass' : ''}`}>
            <MenuButton kind="picture" icon="sliders" label={tr('player.cards.picture')} kbd={primaryKbd(ctl.prefs.playerKeys, 'panelPicture')} open={card?.kind === 'picture'} onToggle={toggleCard} />
            <MenuButton kind="aspect" icon="scan" label={tr('player.cards.aspect')} kbd={primaryKbd(ctl.prefs.playerKeys, 'panelAspect')} open={card?.kind === 'aspect'} onToggle={toggleCard} />
            {s.live ? (
              <MenuButton kind="channels" icon="list" label={tr('iptv.player.channels')} kbd={primaryKbd(ctl.prefs.playerKeys, 'panelChapters')} open={card?.kind === 'channels'} onToggle={toggleCard} />
            ) : (
              <>
                <MenuButton kind="playlist" icon="playlist" label={tr('player.playlist.title')} kbd={primaryKbd(ctl.prefs.playerKeys, 'panelPlaylist')} open={card?.kind === 'playlist'} onToggle={toggleCard} />
                <MenuButton kind="chapters" icon="bookmark" label={s.hasBlurayMenu || (s.discTitles?.length ?? 0) > 1 ? tr('player.titlesAndChapters') : tr('player.cards.chapters')} kbd={primaryKbd(ctl.prefs.playerKeys, 'panelChapters')} open={card?.kind === 'chapters'} onToggle={toggleCard} />
              </>
            )}
            <MenuButton kind="info" icon="info" label={tr('player.cards.info')} kbd={primaryKbd(ctl.prefs.playerKeys, 'panelInfo')} open={card?.kind === 'info'} onToggle={toggleCard} />
          </div>
          <div className={`pod ${overlayLayout ? 'glass' : ''}`}>
            {ctl.prefs.screenshotButton && <IconButton icon="camera" label={tr('player.screenshot')} kbd={primaryKbd(ctl.prefs.playerKeys, 'screenshot')} onClick={() => void actions.screenshot()} />}
            <IconButton icon={fullscreen ? 'minimize' : 'maximize'} label={fullscreen ? tr('player.exitFullscreen') : tr('player.fullscreen')} kbd={primaryKbd(ctl.prefs.playerKeys, 'fullscreen')} onClick={actions.fullscreen} />
          </div>
        </div>
      </div>
      </>}
    </div>
  );

  const stateCard =
    s.error || (s.loading && !s.image) || !s.running ? (
      <div className="pointer-events-none absolute inset-0 flex flex-col items-center justify-center gap-4 text-white">
        {s.error ? (
          <>
            <span className="flex h-14 w-14 items-center justify-center rounded-full" style={{ background: 'rgba(229,72,77,0.16)', color: '#ff6b70' }}>
              <Icon name="circle-alert" level="hero" size={30} still />
            </span>
            <div className="max-w-[440px] text-center">
              <div className="t-lg font-semibold">{tr('player.cannotPlay')}</div>
              <div className="t-base mt-1 text-white/60">{s.error}</div>
            </div>
          </>
        ) : (
          <>
            <span className="busy-ring busy-ring-lg" />
            <div className="max-w-[520px] px-6 text-center">
              <div className="t-base truncate font-medium text-white/85">{s.title || tr('player.opening')}</div>
              <div className="t-xs mt-1 text-white/45">{s.discFromMenu ? tr('player.discHandoffLoading') : tr('player.loading')}</div>
            </div>
          </>
        )}
      </div>
    ) : null;

  const centerPop =
    overlayLayout && feedback?.big && feedback.icon ? (
      <div key={feedback.seq} className="pointer-events-none absolute inset-0 z-10 flex items-center justify-center">
        <span className="center-pop flex h-20 w-20 items-center justify-center rounded-full" style={{ background: 'rgba(0,0,0,0.45)' }}>
          <Icon name={feedback.icon} size={34} color="#fff" still />
        </span>
      </div>
    ) : null;

  // Cards, the scrub bubble, the busy spinner and tooltips drawn in this
  // page (all but the desktop window, which sends them to the popup layer).
  // A card sits above the bottom bar, its arrow over its button: windowed
  // the popup layer ends where the bar begins, so full screen does the same
  // (it used to rise from the button itself, over the progress bar).
  const barTop = (overlayLayout || surface === 'unified') && card ? bottomRef.current?.getBoundingClientRect().top : undefined;
  const barTopKey = barTop === undefined ? -1 : Math.round(barTop);
  const cardAnchor: TipRect | null = useMemo(() => (card ? (barTopKey >= 0 ? { ...card.anchor, top: Math.min(card.anchor.top, barTopKey) } : card.anchor) : null), [card, barTopKey]);
  const localFloats = !remote ? (
    <>
      <BusySpinner busy={busy} />
      <ScrubBubble preview={preview} />
      <PlayerCard kind={card?.kind ?? null} anchor={cardAnchor} ctl={ctl} onClose={() => setCard(null)} />
    </>
  ) : null;

  const pictureCursor = s.image && pic.loose && chromeShown ? { cursor: dragging ? 'grabbing' : 'grab' } : undefined;

  /* ---------- Layouts ---------- */
  if (overlayLayout) {
    return (
      <IconStyleContext.Provider value="line">
        <div
          ref={rootRef}
          className="player-root relative flex h-full w-full flex-col justify-between overflow-hidden"
          data-theme="dark"
          data-native-blur={nativeBlur ? 'on' : undefined}
          style={{ cursor: chromeShown || s.discMenuActive || (cursorAwake && ctl.prefs.hideChrome === 'edge') ? 'default' : 'none', background: surface === 'sim' ? '#000' : 'transparent' }}
          onPointerMove={pokeFromPointer}
          onPointerDown={pokeFromPointer}
          onPointerLeave={onRootPointerLeave}
        >
          {surface === 'sim' && <div className="absolute inset-0">{video}</div>}
          {surface !== 'sim' && <DanmakuLayer ctl={ctl} title={chromeShown && !transitioning} />}
          {/* The picture: everything the islands leave free takes the
              clicks (double click, right click, wheel). */}
          <div className="absolute inset-0" style={pictureCursor} onPointerMove={onPicturePointerMove} onPointerDown={onPicturePointerDown} onClick={onPictureClick} onContextMenu={onPictureContext} onWheel={onPictureWheel} />
          {/* Above that layer: the lyrics take clicks, all else lets them through. */}
          {s.audio && <MusicStage ctl={ctl} layer="full" />}
          {(s.loading || s.error) && stateCard}
          {centerPop}
          {topBar}
          <StatsOverlay open={statsOn} top={logoUrl ? 132 : 100} left={24} kbd={primaryKbd(ctl.prefs.playerKeys, 'statsOverlay')} />
          <HdrSplash format={splash} playKey={s.path} motion="full" />
          <TicketCue path={s.path} surface="overlay" lift={chromeShown ? (bottomRef.current?.offsetHeight ?? 96) - 8 : 0} />
          <SkipButton ctl={ctl} surface="overlay" lift={chromeShown ? (bottomRef.current?.offsetHeight ?? 96) - 8 : 0} />
          {bottomBar}
          {localFloats}
          <TooltipLayer />
        </div>
      </IconStyleContext.Provider>
    );
  }

  return (
    <IconStyleContext.Provider value="line">
      {/* Full screen, this window lies under the overlay's controls: when the
          picture is hidden (a file reloading) its own bars would show through
          as a second layer, so it shows only black then. */}
      <div ref={rootRef} className="player-root relative flex h-full w-full flex-col overflow-hidden" data-theme="dark" data-audio={s.audio || undefined} data-native-blur={nativeBlur ? 'on' : undefined} style={{ background: surface === 'unified' ? 'transparent' : fullscreen && surface === 'window' ? '#000' : '#0b0b0d' }}>
        {fullscreen && surface === 'window' && <div className="absolute inset-0 z-[999]" style={{ background: '#000' }} />}
        {s.audio && !(fullscreen && surface === 'window') && <MusicStage ctl={ctl} layer="backdrop" />}
        {topBar}
        <div ref={videoBoxRef} className="relative min-h-0 flex-1 overflow-hidden" style={{ background: s.audio || surface === 'unified' ? 'transparent' : '#000' }}>
          {video}
          {surface === 'unified' && <DanmakuLayer ctl={ctl} />}
          <div className="absolute inset-0" style={pictureCursor} onPointerMove={onPicturePointerMove} onPointerDown={onPicturePointerDown} onClick={onPictureClick} onContextMenu={onPictureContext} onWheel={onPictureWheel} />
          {s.audio && !(fullscreen && surface === 'window') && <MusicStage ctl={ctl} layer="deck" />}
          {stateCard}
          {!remote && <StatsOverlay open={statsOn} top={TOP_H + 12} left={12} kbd={primaryKbd(ctl.prefs.playerKeys, 'statsOverlay')} />}
          {!remote && <HdrSplash format={splash} playKey={s.path} motion="full" compact />}
          {!remote && <TicketCue path={s.path} surface="local" />}
          {!remote && <SkipButton ctl={ctl} surface="local" />}
        </div>
        {bottomBar}
        {localFloats}
        <TooltipLayer />
      </div>
    </IconStyleContext.Provider>
  );
};

export { fmtTime };

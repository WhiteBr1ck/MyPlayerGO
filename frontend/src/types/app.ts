export type ThemePreference = 'light' | 'dark' | 'system';
export type ResolvedTheme = 'light' | 'dark';

export type MainNavId = 'home'
  | 'servers'
  | 'history'
  | 'favorites'
  | 'downloads'
  | 'iptv'
  | 'calendar'
  | 'search'
  | 'settings'
  | `library:${string}`
  | `server:${string}`
  | `shortcut:${string}`
  | `pin:${string}`
  | `browse:${string}`;

export type ProtocolType = 'SMB' | 'WebDAV' | 'NFS' | 'SFTP' | 'FTP' | 'Jellyfin' | 'Emby' | 'Plex' | '飞牛影视' | '本地';

export type HdrFormat = 'DV P7 FEL' | 'DV P8.1' | 'DV P5' | 'HDR10' | 'SDR';
export type ContainerType = 'BDMV' | 'ISO' | 'MKV' | 'MP4' | 'FILE';
export type MediaKind = 'movie' | 'series' | 'anime' | 'music' | 'image';

export interface MediaTrack {
  id: string;
  mpvId?: number;
  label: string;
  language: string;
  codec: string;
  isDefault?: boolean;
  isForced?: boolean;
  type?: 'ass' | 'srt' | 'pgs';
  requiredFonts?: string[];
}

export interface MediaItem {
  /** A media server's own watched mark. */
  watched?: boolean;
  id: string;
  title: string;
  originalTitle: string;
  year: number;
  kind: MediaKind;
  durationSec: number;
  progress: number;
  lastPlayedAt?: number;
  resolution: '4K' | '1080P' | string;
  hdrFormat: HdrFormat;
  container: ContainerType;
  videoCodec: string;
  audioCodec: string;
  fileSize: string;
  bitrateMbps: number;
  maxCll: number;
  maxFall: number;
  gamut: 'BT.2020' | 'DCI-P3' | 'Rec.709';
  hasBlurayMenu: boolean;
  serverId: string;
  shortcutId?: string;
  path: string;
  streamUrl?: string;
  posterUrl?: string;
  isRealFile?: boolean;
  episodeLabel?: string;
  sizeBytes?: number;
  remoteId?: string;
  /** The title's logo (a media server's, or scraped), for the player. */
  logoUrl?: string;
  /** The home-page library (a folder the user added) it was indexed from. */
  library?: string;
  libraryPath?: string;
  /** The folder of the show it is an episode of (a library scan's files); the home shows it as one poster. */
  showPath?: string;
  /** That folder is one season, better known by its own name. */
  showSeason?: boolean;
  /** A trailer or sample kept beside a video (a library scan's files); the home leaves it out. */
  extra?: boolean;
  /** A wide image (media-server backdrop) when known. */
  backdropUrl?: string;
  /** Pictures a wide card tries before those (a history entry's, from its media server). */
  artTries?: string[];
  /** When it was added or last changed (ms), for 最近添加. */
  modTime?: number;
  posterTheme: {
    base: string;
    mid: string;
    accent: string;
    highlight: string;
    motif: 'beam'
      | 'horizon'
      | 'monolith'
      | 'orbital'
      | 'city'
      | 'prism'
      | 'wave'
      | 'ring'
      | 'grid'
      | 'corridor';
  };
  audioTracks: MediaTrack[];
  subtitleTracks: MediaTrack[];
  chapters: { title: string; timeSec: number }[];
  sampleDialogue: {
    main: string;
    secondary: string;
    assSign: string;
  };
}

/** 实时生成字幕 as the player shows it (Go: service.SpeechState). */
export interface SpeechState {
  phase: '' | 'starting' | 'running' | 'paused' | 'done' | 'error';
  error?: string;
  /** How far the film is written down from where it is. */
  until: number;
  /** What is spoken, '' to find out. */
  lang: string;
  translate: boolean;
  /** 字幕翻译 is there, and translates into this. */
  canTranslate: boolean;
  into: string;
  /** The original shows too. */
  both: boolean;
  problem?: string;
}

/** Where the sound goes (Go: service.AudioOutput); device '' is the system's own. */
export interface AudioOutput {
  device: string;
  name: string;
  passthrough: boolean;
  exclusive: boolean;
  devices: { name: string; description: string }[];
}

/** 字幕自动对轴 as the player shows it (Go: service.SubSyncState). */
export interface SubSyncState {
  phase: '' | 'running' | 'done' | 'unchanged' | 'error';
  error?: string;
  step?: 'reading' | 'listening';
  percent?: number;
  /** What a film on the network makes it read first. */
  bytes?: number;
}

/** 字幕翻译 as the player shows it (Go: service.SubTransState). */
export interface SubTransState {
  phase: '' | 'reading' | 'translating' | 'done' | 'error';
  done: number;
  total: number;
  error?: string;
  engine: 'microsoft' | 'ai';
  model?: string;
  /** false: the AI service isn't set up. */
  ready: boolean;
  lang: string;
  both: boolean;
}

/** A file marked watched or not (Go: store.WatchedItem). */
export interface WatchedItem {
  id: string;
  path: string;
  /** A media server's item: the server keeps the mark. */
  remote?: boolean;
}

/** A song with a heart (收藏的音乐). */
export interface FavoriteSong {
  path: string;
  serverId: string;
  mediaId?: string;
  remoteId?: string;
  title: string;
  artist?: string;
  album?: string;
  durationSec?: number;
  addedAt: number;
}

export interface HistoryEntry {
  mediaId: string;
  title: string;
  path: string;
  serverId: string;
  container: ContainerType;
  hdrFormat: HdrFormat;
  durationSec: number;
  positionSec: number;
  playedAt: number;
  isRealFile?: boolean;
  /** The Jellyfin/Emby item, for its artwork. */
  remoteId?: string;
  /** When this round of watching it began, over all its sittings. */
  startedAt?: number;
}

export type HttpScheme = 'http' | 'https';

export interface ServerLine {
  name?: string;
  scheme?: HttpScheme;
  host: string;
  port?: number;
  path?: string;
}

export interface MountServer {
  id: string;
  name: string;
  /** Free-form note shown under the name. */
  remark?: string;
  protocol: ProtocolType;
  /** http / https for WebDAV, Jellyfin and Emby; ftps for FTP with TLS. */
  scheme?: HttpScheme | 'ftps';
  host: string;
  /** 0 / undefined: the protocol's default port. */
  port?: number;
  /** SMB: share[/folder]; WebDAV: /dav/path; Jellyfin/Emby: base path; NFS: export; SFTP/FTP: folder. */
  path?: string;
  /** Jellyfin / Emby: every address of a server with several, the first its own; the fields above are the one in use. */
  lines?: ServerLine[];
  /** Display form of the endpoint, derived from the fields above. */
  address: string;
  username?: string;
  password?: string;
  /** SFTP: a pasted private key or a key file's path, and its passphrase. */
  privateKey?: string;
  keyPassphrase?: string;
  /** SFTP: the host key remembered on first connection (SHA256:…). */
  hostKey?: string;
  /** NFS: AUTH_UNIX identity, and the MOUNT port (0: ask the portmapper). */
  uid?: number;
  gid?: number;
  mountPort?: number;
  skipTlsVerify?: boolean;
  /** What the app and mpv call themselves to an HTTP server (empty: their own names). */
  userAgent?: string;
  pinned: boolean;
  status: 'online' | 'idle' | 'error' | 'checking';
  itemCount: number;
  latencyMs: number;
  lastError?: string;
  identityLabel?: string;
  /** Folders indexed into the home page (empty: the configured root). */
  libraryPaths?: string[];
  /** WebDAV and cloud drives: folder requests a second and at the same time (0: the app's choice, -1: no limit). */
  reqRate?: number;
  reqParallel?: number;
  /** When the home folders are read again; '' is the app's choice. */
  rescan?: '' | 'start' | '5m' | '15m' | '30m' | '1h' | '6h' | '12h' | '24h' | '7d' | 'manual';
  /** Came from the account's sync without its login: the user still has to enter it. */
  needsLogin?: boolean;
}

export interface ServerTestResult {
  ok: boolean;
  latencyMs: number;
  message: string;
  detail?: string;
  /** SMB shares found on the host, when the path names none. */
  shares?: string[];
  /** SFTP: the server's host key fingerprint. */
  hostKey?: string;
  /** Server name / version reported by Jellyfin/Emby. */
  serverName?: string;
  version?: string;
}

export type DirEntryKind = 'folder' | 'video' | 'audio' | 'disc' | 'library' | 'series' | 'season' | 'share';

export interface DirEntry {
  name: string;
  path: string;
  kind: DirEntryKind;
  size: number;
  modTime: number;
  posterUrl?: string;
  year?: number;
  childCount?: number;
  media?: MediaItem;
}

/** What a folder of a share shows for itself. */
export interface FolderCover {
  /** The poster in it. */
  posterUrl?: string;
  /** The one film in it. */
  film?: MediaItem;
  /** A show's folder. */
  series?: boolean;
  /** The show it holds, in it or in season folders: an episode to match and every episode's media ID, in order. */
  show?: { sample: MediaItem; ids: string[]; season?: boolean };
}

/** An episode of a show's folder, with the numbers its name gives. */
export interface FolderEpisode {
  item: MediaItem;
  season: number;
  episode: number;
}

export interface DirListing {
  serverId: string;
  path: string;
  title: string;
  /** Breadcrumb trail from the root to path. */
  crumbs: { name: string; path: string }[];
  entries: DirEntry[];
  /** The pictures in it that aren't some film's artwork. */
  images?: DirEntry[];
}

/** A folder pinned to the sidebar. */
export interface SidebarPin {
  id: string;
  /** The server id, or the local shortcut id when kind is 'shortcut'. */
  serverId: string;
  kind: 'server' | 'shortcut';
  path: string;
  name: string;
}

export interface ProbeVideo {
  codec: string;
  profile: string;
  width: number;
  height: number;
  fps: number;
  pixelFormat: string;
  primaries: string;
  transfer: string;
  matrix: string;
  range: string;
  hdrFormat: string;
  doviProfile: number;
  doviEl?: string;
  maxCll: number;
  maxFall: number;
  aspect: string;
}

export interface ProbeResult {
  format: string;
  durationSec: number;
  sizeBytes: number;
  bitrateMbps: number;
  video?: ProbeVideo;
  tracks: MpvTrack[];
  chapters: number;
  metadata: Record<string, string>;
  chapterList?: { start: number; title: string }[];
  /** The 媒体信息 sheet's content (MediaInfo's, else built from the mpv probe). */
  report?: MediaInfoReport;
}

/** One label/value line; key is the MediaInfo field (or "mpg.*"). */
export interface MediaInfoRow {
  key: string;
  label: string;
  value: string;
}

export interface MediaInfoSection {
  kind: 'general' | 'video' | 'audio' | 'text' | 'image' | 'menu' | 'other';
  /** 通用, 视频 #1, 音频 #2, 文本, 菜单 */
  title: string;
  /** Short words for the section's header ("英语", "TrueHD", "7.1"). */
  summary?: string[];
  rows: MediaInfoRow[];
}

export interface MediaInfoChip {
  text: string;
  kind: 'res' | 'hdr' | 'codec' | 'audio' | 'feature' | 'size' | 'duration';
}

export interface MediaInfoReport {
  /** "MediaInfo 26.10" or "mpv" */
  engine: string;
  chips: MediaInfoChip[];
  sections: MediaInfoSection[];
}

export interface ItemPerson {
  id?: string;
  name: string;
  role: string;
  type: string;
  imageUrl?: string;
}

/** A genre or studio (id + name), or a page elsewhere (name + url). */
export interface MSLink {
  id?: string;
  name: string;
  url?: string;
}

/** A stream of a media source, as the server describes it. */
export interface MSStream {
  type: 'Video' | 'Audio' | 'Subtitle' | string;
  index: number;
  codec: string;
  profile?: string;
  title?: string;
  displayTitle?: string;
  language?: string;
  width?: number;
  height?: number;
  bitDepth?: number;
  bitRate?: number;
  frameRate?: number;
  aspectRatio?: string;
  videoRange?: string;
  videoRangeType?: string;
  colorPrimaries?: string;
  colorTransfer?: string;
  colorSpace?: string;
  dvProfile?: number;
  channels?: number;
  channelLayout?: string;
  sampleRate?: number;
  isDefault?: boolean;
  isForced?: boolean;
  isExternal?: boolean;
}

/** One version (file) of a film. */
export interface MSSource {
  id: string;
  name: string;
  path?: string;
  container: string;
  size?: number;
  bitrate?: number;
  streams: MSStream[];
  /** Plays this version (signed for this session). */
  streamUrl?: string;
  /** A disc image or folder (an ISO, a BDMV folder). */
  disc?: boolean;
}

/** An actor's or a director's page. */
export interface MSPerson {
  id: string;
  name: string;
  overview?: string;
  born?: string;
  died?: string;
  birthplace?: string;
  imageUrl?: string;
  links: MSLink[];
}

/** A media server's details of a film or episode. */
export interface ItemDetail {
  id: string;
  type?: string;
  name: string;
  originalTitle: string;
  overview: string;
  tagline: string;
  genres: string[];
  genreLinks?: MSLink[];
  studios?: string[];
  studioLinks?: MSLink[];
  tags?: string[];
  externalLinks?: MSLink[];
  premiereDate?: string;
  endDate?: string;
  dateAdded?: string;
  status?: string;
  criticRating?: number;
  seasonCount?: number;
  episodeCount?: number;
  sources?: MSSource[];
  year: number;
  runtimeSec: number;
  rating: number;
  officialRating: string;
  posterUrl?: string;
  backdropUrl?: string;
  logoUrl?: string;
  /** All of a media server's item's backdrops, and its TMDB id. */
  backdrops?: string[];
  tmdbId?: number;
  people: ItemPerson[];
  seriesName?: string;
  episodeLabel?: string;
  played: boolean;
  positionSec: number;
}

/* ---------- Jellyfin / Emby / Plex ---------- */

/** A cloud drive's sign-in under way (service/drives.go). */
export interface DriveSignInState {
  id: number;
  kind: string;
  phase: 'loading' | 'qr' | 'scanned' | 'page' | 'opening' | 'done' | 'error' | 'cancelled';
  qr?: string;
  error?: string;
  server?: MountServer;
}

/** Something a drive's driver asks for (OpenList's own description). */
export interface DriveField {
  name: string;
  type: string;
  default: string;
  options: string;
  required: boolean;
  help: string;
}

/** A drive signed in to by filling in its fields. */
export interface DriveFormInfo {
  kind: string;
  driver: string;
  fields: DriveField[];
  more: DriveField[];
  tokenUrl?: string;
}

/** 日历: one show of the week's broadcasts (Go: service/calendar.go). */
export interface CalendarItem {
  /** Bangumi's subject. */
  id: number;
  title: string;
  original?: string;
  /** 1 (Monday) to 7: the local day it airs on, by its time where that is known. */
  weekday: number;
  /** When this week's episode airs (unix ms), 0 while only the day is known. */
  at: number;
  /** This week's episode, 0 when it can't be told; and how many there will be. */
  ep: number;
  eps: number;
  score: number;
  /** People watching it, Bangumi's measure of how popular it is. */
  doing: number;
  coverUrl?: string;
  tmdbId?: number;
  /** In the user's Bangumi collection as 在看, and episodes seen (there or here). */
  watching: boolean;
  seen: number;
  /** Something to play is in the library or on a media server. */
  have: boolean;
  /** Where it is from: jp, cn, west or other. */
  region: string;
}

export interface CalendarState {
  items: CalendarItem[];
  /** Unix ms of when the list was read, 0 before it was. */
  at: number;
  loading: boolean;
  error?: string;
  /** Signed in to Bangumi: 在看 can be asked for. */
  signedIn: boolean;
}

/** The big picture of a show, fetched when it is about to be shown. */
export interface CalendarArt {
  id: number;
  backdropUrl?: string;
  logoUrl?: string;
  overview?: string;
  genres: string[];
}

export interface CalendarEpisode {
  ep: number;
  title: string;
  /** "2026-10-05". */
  air?: string;
  stillUrl?: string;
  overview?: string;
  runtimeMin?: number;
  seen: boolean;
  /** How far it was watched, 0 to 1 (0 when not or to its end). */
  progress: number;
}

/** A place one show can be played from: a disk or share, or one media server. */
export interface CalendarSource {
  key: string;
  kind: 'local' | 'share' | 'server';
  /** What the user calls it. */
  name: string;
  protocol: string;
  serverId: string;
  /** The show's own page: a media server's series. */
  seriesId?: string;
  /** What to play, by episode number. */
  episodes: Record<number, MediaItem>;
  /** Unix ms of when something was last played from here. */
  playedAt: number;
}

export interface CalendarShow extends CalendarItem {
  art: CalendarArt;
  posterUrl?: string;
  /** The day it began, "2026-10-05". */
  airs?: string;
  cast: MetaPerson[];
  episodes: CalendarEpisode[];
  /** The one to use first comes first. */
  sources: CalendarSource[];
  /** Texts or sources are still to come (myplayergo:calendar-show follows). */
  looking: boolean;
  bangumiUrl: string;
  tmdbUrl?: string;
}

/** The Bangumi sign-in, and how syncing with it goes. */
export interface BangumiState {
  /** '' while nobody is signed in. */
  user: string;
  /** The token no longer holds. */
  lost?: boolean;
  syncing?: boolean;
  /** Unix ms. */
  synced?: number;
  error?: string;
  /** Media servers' episodes are marked too. */
  servers: boolean;
}

/** The Trakt sign-in, and how syncing with it goes. */
export interface TraktState {
  /** '' while nobody is signed in. */
  user: string;
  /** The sign-in no longer holds. */
  lost?: boolean;
  syncing?: boolean;
  /** Unix ms. */
  synced?: number;
  error?: string;
  /** What plays from media servers is told too. */
  servers: boolean;
  /** While signing in: the code to confirm on url. */
  code?: string;
  url?: string;
}

/** A Plex sign-in in progress: the user confirms the code on authUrl. */
export interface PlexPin {
  id: number;
  code: string;
  authUrl: string;
}

/** The Plex account that signed in (token empty while it waits). */
export interface PlexAccount {
  token: string;
  username: string;
}

/** A server the Plex account can use, with the address that answered. */
export interface PlexServer {
  name: string;
  owned: boolean;
  token: string;
  scheme: 'http' | 'https';
  host: string;
  port: number;
  local: boolean;
  relay: boolean;
  online: boolean;
  version?: string;
  clientId: string;
}

export type MSType = 'Movie' | 'Series' | 'Season' | 'Episode' | 'BoxSet' | 'CollectionFolder' | 'Folder' | 'Video' | 'UserView' | string;

/** One item of a media server. */
export interface MSItem {
  parts?: MSItem[];
  resumePart?: number;
  partsUnavailable?: boolean;
  id: string;
  serverId: string;
  type: MSType;
  collectionType?: string | null;
  name: string;
  originalTitle?: string | null;
  year?: number;
  overview?: string | null;
  genres: string[];
  posterUrl?: string | null;
  backdropUrl?: string | null;
  thumbUrl?: string | null;
  logoUrl?: string | null;
  rating?: number;
  officialRating?: string | null;
  runtimeSec?: number;
  positionSec?: number;
  played: boolean;
  favorite: boolean;
  unplayedCount?: number;
  childCount?: number;
  seriesId?: string | null;
  seriesName?: string | null;
  seasonId?: string | null;
  seasonName?: string | null;
  index?: number;
  parentIndex?: number;
  episodeLabel?: string | null;
  premiereDate?: string | null;
  dateCreated?: number;
  status?: string | null;
  /** What a library or a series holds. */
  itemCount?: number;
  episodeCount?: number;
  /** Set for playable items. */
  media?: MediaItem | null;
}

export interface MSUser {
  id: string;
  name: string;
  avatarUrl?: string | null;
  isAdmin: boolean;
}

export interface MSShelf {
  view: MSItem;
  items: MSItem[];
}

export interface MSHome {
  serverId: string;
  serverName: string;
  product: string;
  user: MSUser;
  views: MSItem[];
  resume: MSItem[];
  nextUp: MSItem[];
  latest: MSShelf[];
  featured: MSItem[];
  favorites: MSItem[];
  /** Libraries whose newest items are still to come (msLatest). */
  pending: string[];
  /** The libraries' sizes are still to come (msViewCounts). */
  needCounts?: boolean;
}

/** How much one library holds (type: its collection type). */
export interface MSViewCount {
  id: string;
  type: string;
  items: number;
  episodes: number;
  ok: boolean;
}

export type MSSort = 'name' | 'added' | 'premiere' | 'rating' | 'runtime' | 'played' | 'random';
export type MSFilter = 'unplayed' | 'played' | 'favorite' | 'resumable';

export interface MSQuery {
  parentId?: string;
  types?: string[];
  sortBy?: MSSort;
  sortOrder?: 'asc' | 'desc';
  filters?: MSFilter[];
  genres?: string[];
  personIds?: string[];
  studioIds?: string[];
  tags?: string[];
  years?: number[];
  search?: string;
  start?: number;
  limit?: number;
  recursive?: boolean;
}

export interface MSPage {
  items: MSItem[];
  total: number;
}

export interface SpeedTestProgress {
  id: number;
  phase: 'finding' | 'latency' | 'reading' | 'done' | 'error';
  file: string;
  latencyMs: number;
  bytes: number;
  elapsedMs: number;
  /** Megabytes per second. */
  mbps: number;
  peakMbps: number;
  error?: string;
}

export interface FolderShortcut {
  id: string;
  name: string;
  sourceLabel: ProtocolType;
  path: string;
  itemCount: number;
}

export type LocalLibraryType = 'movie' | 'tv' | 'anime' | 'vr' | 'mixed';
export type LocalLibraryScrapeMode = '' | 'local_only' | 'local_first' | 'online' | 'off';
export type LocalLibrarySaveNfo = '' | 'on' | 'off';
export type LocalLibraryViewMode = '' | 'poster' | 'backdrop' | 'folder' | 'list';
export type LocalLibrarySortBy = 'added' | 'release' | 'name' | 'year' | 'rating' | 'random';
export type LocalLibraryFilter = 'all' | 'unplayed' | 'played' | 'favorite' | 'resumable' | 'unmatched';
export type LocalLibraryRescan = '' | 'start' | '12h' | '24h' | 'manual';
export type LocalLibraryMediaInfoMode = '' | 'persist' | 'restore' | 'off';

export interface LocalLibraryScanPolicy {
  maxDepth?: number;
  maxItems?: number;
  excludeDirs?: string[];
  rescan?: LocalLibraryRescan;
  includeExtra?: boolean;
  mediaInfoMode?: LocalLibraryMediaInfoMode;
  mediaInfoDir?: string;
}

export interface LocalLibraryScrapePolicy {
  mode?: LocalLibraryScrapeMode;
  nfoOnline?: boolean | null;
  providers?: string[];
  ownSources?: string[];
  language?: string;
  saveNfo?: LocalLibrarySaveNfo;
  autoScrape?: boolean | null;
}

export interface LocalLibrary {
  id: string;
  name: string;
  type: LocalLibraryType;
  folders: string[];
  pinned: boolean;
  showOnHome: boolean;
  viewMode?: LocalLibraryViewMode;
  sortBy?: LocalLibrarySortBy | '';
  sortOrder?: 'asc' | 'desc' | '';
  scan: LocalLibraryScanPolicy;
  scrape: LocalLibraryScrapePolicy;
  createdAt: number;
}

export interface LibraryScanStatus {
  libraryId: string;
  running: boolean;
  phase: '' | 'walking' | 'local-meta' | 'done' | 'cancelled' | 'error';
  scannedDirs: number;
  scannedFiles: number;
  totalItems: number;
  unitCount: number;
  added: number;
  removed: number;
  offlineRoots?: string[];
  lastScanned?: number;
  error?: string;
}

export interface LocalLibraryQuery {
  filter?: LocalLibraryFilter;
  kind?: 'all' | 'movie' | 'show';
  genre?: string;
  actor?: string;
  year?: number;
  folder?: string;
  search?: string;
  sortBy?: LocalLibrarySortBy;
  sortOrder?: 'asc' | 'desc';
  seed?: number;
  start?: number;
  limit?: number;
}

export interface LocalLibraryMoviePart {
  label: string;
  order: number;
  item: MediaItem;
  watched: boolean;
  progress?: number;
  playedAt?: number;
}

export interface LocalLibraryCard {
  kind: 'movie' | 'show';
  key: string;
  title: string;
  originalTitle?: string;
  year?: number;
  releaseDate?: string;
  rating?: number;
  posterUrl?: string;
  backdropUrl?: string;
  genres?: string[];
  tags?: string[];
  actors?: string[];
  partLabel?: string;
  partCount?: number;
  parts?: LocalLibraryMoviePart[];
  resumePart?: number;
  addedAt?: number;
  matched: boolean;
  watched: boolean;
  favorite: boolean;
  progress?: number;
  item?: MediaItem;
  showPath?: string;
  episodeCount?: number;
  specialCount?: number;
  extraCount?: number;
  watchedCount?: number;
  seasonCount?: number;
  sample?: MediaItem;
  episodeIds?: string[];
  rootFolders?: string[];
}

export interface LocalLibraryActorFacet {
  name: string;
  count: number;
}

export interface LocalLibraryFacets {
  genres: string[];
  actors?: LocalLibraryActorFacet[];
  years: number[];
  folders: string[];
}

export interface LocalLibraryPage {
  items: LocalLibraryCard[];
  total: number;
  totalFiles: number;
  facets: LocalLibraryFacets;
  offlineRoots?: string[];
}

export interface LocalLibraryShowEpisode {
  item: MediaItem;
  season: number;
  episode: number;
  category?: 'main' | 'special' | 'bonus';
  conflict?: boolean;
}

export interface LocalLibraryShowDetail {
  key: string;
  title: string;
  posterUrl?: string;
  backdropUrl?: string;
  episodes: LocalLibraryShowEpisode[];
  extras?: LocalLibraryShowEpisode[];
  conflictCount?: number;
  rootFolders?: string[];
}

export interface LocalLibraryHomeEntry {
  library: LocalLibrary;
  total: number;
  totalFiles: number;
  coverUrl?: string;
  coverPosterUrl?: string;
  offlineRoots?: string[];
  items: LocalLibraryCard[];
}

export interface LocalLibraryHomePayload {
  libraries: LocalLibraryHomeEntry[];
  hero: MediaItem[];
}

export interface FontFolder {
  id: string;
  path: string;
  enabled: boolean;
  recursive: boolean;
  fontCount: number;
  status: 'indexed' | 'scanning';
  families: string[];
}

/** 画质, 交互, 专业, 字体. */
export type ExtensionCategory = 'quality' | 'interact' | 'pro' | 'font';

export interface ExtensionItem {
  id: string;
  name: string;
  category: ExtensionCategory;
  version: string;
  /** The download's size (extSize shows it); size is only a label for one the catalogue lacks. */
  sizeBytes?: number;
  size: string;
  author: string;
  installed: boolean;
  enabled: boolean;
  tag: string;
  /** builtin: part of the app, a switch only. download: fetched on request, can be removed. */
  kind?: 'builtin' | 'download';
  /** The installed copy doesn't fit this build (HDR 分析's shader): not used until updated. */
  outdated?: boolean;
  /** 画面增强 (ext-enhance) only: its parts' switches. */
  enhance?: EnhanceFeatures | null;
}

/** 画面增强's parts. One works only while the extension is on too; Anime4K
 * also needs its download (anime4kInstalled follows the disk). */
export interface EnhanceFeatures {
  anime4k: boolean;
  anime4kInstalled: boolean;
  /** 影视放大 (CB1 NScale), which comes with version 1.1 of the extension. */
  nscale: boolean;
  nscaleInstalled: boolean;
  sdrToHdr: boolean;
  hdrToSdr: boolean;
  interp: boolean;
  rtx: boolean;
}

/** A switchable part of 画面增强. */
export type EnhanceFeatureKey = 'anime4k' | 'nscale' | 'sdrToHdr' | 'hdrToSdr' | 'interp' | 'rtx';

/** An extension download's state (phase '' when none runs). */
/** The extension catalogue (ExtensionCatalog): state ok | none (not published) | unavailable. */
export interface ExtensionCatalog {
  state: 'ok' | 'none' | 'unavailable';
  items: { id: string; version: string; size: number; newer: boolean; compatible: boolean; minApp?: string; platformUnavailable?: boolean }[];
  /** Installed version of each downloadable extension ('' when not installed). */
  installed: Record<string, string>;
}

export interface ExtensionProgress {
  id: string;
  phase: '' | 'download' | 'verify' | 'extract' | 'done' | 'error' | 'stopped';
  bytes: number;
  total: number;
  error?: string;
  /** The zip's address when its download failed for good. */
  url?: string;
}

export interface LocalProfile {
  id: string;
  /** 用户名: the account's identity (its sync file's name), chosen when it is made, never changed. */
  username?: string;
  /** 显示名称: shown everywhere, editable and synced. */
  name: string;
  initials: string;
  /** 自定义签名: an optional short line shown under the name instead of the sync status. */
  signature?: string;
  /** The avatar when there is no picture. */
  emoji?: string;
  /** A picture, as a small data URL. */
  avatar?: string;
  /** A cloud account (云端账户, synced through the WebDAV folder below); off: a local one. */
  syncEnabled: boolean;
  /** The sync folder in one line (display). */
  syncTarget: string;
  lastSynced: string;
  syncScheme?: HttpScheme;
  syncHost?: string;
  syncPort?: number;
  syncPath?: string;
  syncUser?: string;
  syncPassword?: string;
  syncSkipTls?: boolean;
  /** Or a folder on one of the account's own servers (replaces the WebDAV fields above). */
  syncServerId?: string;
  /** That folder, as browsing names it. */
  syncFolder?: string;
  /** The account's ID in its sync folder (set by the sync). */
  syncId?: string;
  /** No sync on start, every few minutes and on quit. */
  autoSyncOff?: boolean;
  /** Why the last sync failed. */
  syncError?: string;
  /** This PC holds the 账户密码's key (the servers' logins sync). */
  loginSync?: boolean;
  /** The cloud account has an 账户密码 (without loginSync, this PC needs it). */
  loginRemote?: boolean;
}

export type AssOverrideScope = 'text-only' | 'ass-dialogue' | 'force-all';
export type ToneMappingAlgo = 'bt.2446a' | 'spline' | 'st2094-40' | 'reinhard' | 'clip';
export type GamutMappingMode = 'perceptual' | 'relative' | 'saturation' | 'clip';
export type AnalysisMode = 'off' | 'false-color' | 'gamut-warning';
/** HDR 分析's measuring overlays, each on its own (drawn by mpv over the picture). */
export interface AnalysisOverlays {
  /** The frame's brightest and darkest spots, marked with their nits. */
  markers: boolean;
  /** Average / brightest / darkest light of the frame. */
  card: boolean;
  /** CIE 1976 u′v′ chart of the frame with gamut coverage. */
  cie: boolean;
  /** Waveform: light in nits across the picture. */
  scope: boolean;
  /** 采样频率: measurements a second; 0 is every frame. */
  rate?: number;
}

export interface SubtitleStyleSettings {
  fontSize: number;
  scaleX: number;
  scaleY: number;
  letterSpacing: number;
  verticalPos: number;
  outlineWidth: number;
  assOverrideScope: AssOverrideScope;
  delayMs: number;
  /** #rrggbb */
  textColor: string;
  outlineColor: string;
  bold: boolean;
  italic: boolean;
  /** The text's opacity with its border and shadow, in percent (unset = 100). */
  textOpacity?: number;
  /** The border and the drop shadow of text subtitles (widths in mpv's units). */
  outline: boolean;
  shadow: boolean;
  shadowOffset: number;
  /** Every subtitle's size, ASS and pictures too, in percent. */
  globalScale: number;
  /** Where the second subtitle sits: the top, or just above the main one. */
  secondaryPos: 'top' | 'bottom';
  /** Text subtitles' font family ('' = the fallback font). */
  fontFamily: string;
  /** A translucent box behind text subtitles, and its opacity in percent. */
  background: boolean;
  backgroundOpacity: number;
  /** On an HDR display, subtitles stay at SDR white instead of the display's peak. */
  sdrPeak: boolean;
  /** Subtitle brightness while sdrPeak holds it down, in % of SDR white (unset = 100). */
  sdrPeakLevel?: number;
  /** The position moves dialogue only; picture subtitles (PGS) stay put. */
  posDialogueOnly: boolean;
}

export interface HdrToneMappingSettings {
  algorithm: ToneMappingAlgo;
  /** The display's peak in nits; 0 = automatic. */
  targetPeak: number;
  computePeak: boolean;
  gamutMode: GamutMappingMode;
  contrastRecovery: number;
  splitCompare: boolean;
  splitPosition: number;
  /** The HDR look. */
  toneMode: ToneMode;
  /** Where the film's highlights are cut before mapping, in nits; 0 follows the display. */
  clipPeak: number;
  /** The mapping preset (an extension) these settings came from: its curve, contrast recovery and display peak apply while it is installed. */
  preset?: string;
}

/** An HDR mapping preset a plugin brings (HdrPresets). */
export interface HdrPreset {
  id: string;
  name: string;
  nameEn?: string;
  /** A plugin's preset: its name by language. */
  names?: PluginText;
  hdr: HdrToneMappingSettings;
}

/** A plugin's text: by language, or under '' for every one. */
export type PluginText = Record<string, string>;

/** #rrggbb each; one left out stays the app's own. */
export interface PluginColors {
  accent?: string;
  window?: string;
  canvas?: string;
  raised?: string;
  sunken?: string;
}

export interface PluginTheme {
  /** "author.name/theme" */
  id: string;
  name: PluginText;
  light: PluginColors;
  dark: PluginColors;
}

export interface PluginShader {
  id: string;
  name: PluginText;
  description: PluginText;
  for: 'all' | 'sdr' | 'hdr';
  on: boolean;
  /** mpv couldn't use it, and it was switched off. */
  failed: boolean;
}

/** A third-party plugin (Go: service.PluginInfo). */
export interface PluginInfo {
  id: string;
  version: string;
  name: PluginText;
  description: PluginText;
  author: string;
  homepage: string;
  license: string;
  shaders: PluginShader[];
  hdrPresets: { id: string; name: PluginText }[];
  themes: PluginTheme[];
  enabled: boolean;
  /** Why the installed files can't be used ('' when they can). */
  broken: string;
}

/** A checked plugin waiting for the user's yes. */
export interface PluginOffer {
  token: string;
  plugin: PluginInfo;
  /** The installed version it replaces ('' none, '?' unreadable). */
  replaces: string;
}

/** What became of the file picked for 从文件安装 (all empty: nothing was picked). */
export interface PluginPick {
  /** One of the app's own extensions, installed at once. */
  extension: string;
  offer: PluginOffer | null;
  /** Why a plugin was turned down. */
  refused: string;
}

export type ToneMode = 'standard' | 'detail' | 'bright' | 'dynamic';

export interface SoftwareSettings {
  theme: ThemePreference;
  windowFrameMode: 'floating' | 'fullscreen';
  language: 'zh-CN' | 'zh-TW' | 'en-US';
  fileAssociation: boolean;
  standaloneOnOpen: boolean;
  preferredAudioLang: string;
  preferredSubLang: string;
  autoLoadExternalSub: boolean;
  subChoiceOff?: boolean;
  audioChoiceOff?: boolean;
  hwdecMode: 'd3d11va' | 'auto-copy' | 'd3d11va-copy' | 'videotoolbox' | 'auto' | 'software';
  rememberProgress: boolean;
  /** Films start at the speed the player was left at (this PC's). */
  rememberSpeed?: boolean;
  fallbackFont: string;
  cacheSizeMb: number;
  prefetchThreads: number;
  scraperSource: 'TMDB' | 'Bangumi' | 'TMDB + Bangumi';
  writeNfo: boolean;
  javaHomePath: string;
  /** "graphite" (default), a preset id, or #rrggbb. */
  accent: string;
  /** "solid": drawn by the app (identical on every PC); "system": Windows material. */
  /** The plugin's theme in use, "author.name/theme" ('' the app's own). */
  themePack?: string;
  /** The user picked an accent over the theme's. */
  themeAccentOff?: boolean;
  windowMaterial: 'solid' | 'system';
  /** The app's own motion level, independent of Windows' animation setting. */
  motion: 'full' | 'reduced';
  /** 关闭模糊: every blur off (solid panels), for slower PCs. */
  blurOff?: boolean;
  /** The player blurs the picture under its buttons and menus. */
  playerGlass?: boolean;
  /** The home's posters go downwards instead of sideways. */
  homeWrap?: boolean;
  /** The regions 日历 leaves out. */
  calendarHide?: string[];
  /** The sidebar's own entries: their order, and those not shown. */
  sidebarMain?: SidebarEntry[];
  sidebarHide?: SidebarEntry[];
  /** The welcome page without 最近播放. */
  welcomeRecentOff?: boolean;
  /** A film's preview on its card under the pointer. */
  hoverPreview?: '' | 'local' | 'all';
  /** Frames over the progress bar: 'auto' = local files only. */
  scrubPreview: 'auto' | 'on' | 'off';
  /** Stills for files without artwork: 'auto' = files on this PC only. */
  frameThumbs: 'auto' | 'on' | 'off';
  /** Keeps the network speed in the player's top bar. */
  showNetSpeed: boolean;
  homeStyle: HomeStyle;
  /** Hint banners the user closed. */
  hiddenTips: string[];
  /** Shows the account (avatar, name, sync); off by default. */
  accountEnabled: boolean;
  /** The first-launch 引导 on this PC: 'pending' shows it (Go settles it when the state opens). */
  onboarding?: 'pending' | 'done' | '';
  /** Preferred track languages, in order ("orig": the film's own). */
  audioLangs: string[];
  subLangs: string[];
  /** Arrow keys' jump, and the buttons' / J L's, in seconds. */
  seekShortSec: number;
  seekLongSec: number;
  /** 快进 and 快退 (buttons, arrow keys, J and L), in seconds. */
  seekForwardSec: number;
  seekBackSec: number;
  /** The speed while a seek key is held; 0 or none: 2.5, -1: off. */
  holdSpeed?: number;
  /** Jumps land on keyframes: instant, a little less exact. */
  keyframeSeek: boolean;
  /** Closing the library window keeps the app in the notification area. */
  closeToTray: boolean;
  /** Match films on the user's shares with TMDB. */
  scrapeEnabled: boolean;
  /** TMDB v3 API key or v4 read token. */
  tmdbKey: string;
  /** Enabled metadata sources, most trusted first. */
  scrapeProviders: string[];
  /** The camera in the player's toolbar. */
  screenshotButton: boolean;
  /** No HDR format mark when an HDR film starts. */
  hideHdrSplash?: boolean;
  /** A display in the desktop's Dolby Vision mode stays in it while HDR plays (Windows). */
  keepDolbyVision?: boolean;
  /** No 观影票根 offered when a finished film's player closes. */
  ticketPromptOff?: boolean;
  /** 跳过片头/片尾 (episodes): skip without asking; the outro's button
   * doesn't play the next episode; no background audio analysis. */
  skipAutoIntro?: boolean;
  skipAutoOutro?: boolean;
  skipNext?: boolean;
  /** Playing from the library while a file plays opens another player. */
  multiInstance?: boolean;
  /** The player window opens in the middle of the screen / at the film's own size. */
  playerCentered?: boolean;
  playerFilmSize?: boolean;
  /** A click on the picture pauses. */
  clickPause?: boolean;
  /** Search: no file-name index (nor crawl); folder names / path words left out of it; no TMDB scope; no recent searches. */
  searchIndexOff?: boolean;
  searchExclude?: string[];
  searchOnlineOff?: boolean;
  searchHistoryOff?: boolean;
  /** No 最近播放 in the empty search panel. */
  searchPlayedOff?: boolean;
  /** clipboard, saveas (ask each time) or folder (straight into screenshotFolder). */
  screenshotMode: 'clipboard' | 'saveas' | 'folder';
  screenshotFolder: string;
  /** The saving modes copy the picture too. */
  screenshotCopy: boolean;
  /** The files' format; jxr (Windows only) and avif keep an HDR film's HDR. */
  screenshotFormat?: ScreenshotFormat;
  /** Pictures of adult films are blurred (Go marks their addresses: vfs/adult.go). */
  blurAdult?: boolean;
  /** What the player does when a file ends. */
  endAction: EndAction;
  /** The next film of the playlist follows by itself. */
  autoNext?: boolean;
  /** What follows a song. */
  musicEnd?: 'next' | 'stop';
  /** When the player's bars hide in full screen (absent: 3 seconds). */
  fullscreenHideChrome?: FullscreenHide;
  /** Matched films show their scraped title instead of the file name. */
  showScrapedTitle: boolean;
  /** Match files as they are shown; off = only when the user asks. */
  scrapeAuto: boolean;
  /** Fill what an NFO next to a film lacks from the network; off = the NFO as it is. */
  scrapeNfoOnline?: boolean;
  /** Write what was scraped next to the films, into the user's folders (this PC's). */
  saveNfo?: boolean;
  /** Language of scraped titles/overviews ('' = zh-TW with the interface in it, else zh-CN) and preferred release country ('' = none). */
  scrapeLanguage: string;
  scrapeRegion: string;
  /** Open Blu-ray discs into their interactive menu by default instead of skipping straight to the main feature. */
  blurayMenuEnabled?: boolean;
  /** Keep the disc in its menu while the feature plays (no handover to direct playback). */
  discMenuKeep?: boolean;
  /** 字幕翻译: '' = Microsoft, 'ai' = the user's own AI service (protocol, address, model, key). */
  subTransEngine?: '' | 'ai';
  subTransProtocol?: string;
  subTransBaseUrl?: string;
  subTransModel?: string;
  subTransKey?: string;
  /** Target language ('' = zh-CN), and the original under the translation. */
  subTransLang?: string;
  subTransBoth?: boolean;
  /** 弹幕: the server's address (its token is part of it). */
  danmakuServer?: string;
  danmakuOff?: boolean;
  /** 快捷键: action id → key specs the user bound (missing actions use the defaults). */
  playerKeys?: Record<string, string[]>;
  /** Other addresses for the film data ('' = the sources' own). */
  tmdbApiUrl?: string;
  tmdbImageUrl?: string;
  bangumiApiUrl?: string;
  bangumiImageUrl?: string;
  /** The user's own scraping sources, in order, after scrapeProviders; tokens by address. */
  scrapeSources?: ScrapeSource[] | null;
  scrapeTokens?: Record<string, string> | null;
  /** The music screen: '' the record player, 'cover' the album's cover. */
  musicStyle?: '' | 'cover';
  /** 歌词: hidden on the music screen; not looked for online. */
  lyricsOff?: boolean;
  lyricsOnlineOff?: boolean;
  /** The screen's brightness isn't shown beside a picture. */
  pictureDisplayOff?: boolean;
  /** 网络代理: '' the system's, 'off', or 'custom', the one at proxyUrl. */
  proxyMode?: '' | 'off' | 'custom';
  proxyUrl?: string;
  /** 在线字幕: the user's keys. */
  assrtKey?: string;
  openSubKey?: string;
  /** 关于 › 更新: 自动检查更新 off, 检查频率 in days (1, 3, 7), 自动下载更新 off. */
  updateCheckOff?: boolean;
  updateCheckDays: number;
  updateDownloadOff?: boolean;
  /** 扩展插件 › 自动更新扩展 off (this computer's). */
  extAutoUpdateOff?: boolean;
  /** 下载: the folder ('' = the default, reported in DownloadsState.dir). */
  downloadDir: string;
  /** Downloads at once (0 = 2). */
  downloadConcurrency: number;
  /** Speed limit in MB/s (0 = none). */
  downloadLimitMBps: number;
  /** Downloads keep going while something plays online (off: they pause). */
  downloadKeepWhilePlaying: boolean;
  /** A download is deleted once it was watched to the end. */
  downloadDeleteWatched: boolean;
  /** VR 全景播放 settings. */
  vrAutoDetectOff?: boolean;
  vrAuto2to1?: boolean;
  vrDefaultFov?: number;
  vrInvertMouse?: boolean;
  vrSensitivity?: number;
  vrLimit180Off?: boolean;
  vrKeywords?: string[];
}

export type VrGeometry = 'flat' | '180' | '360' | 'fisheye' | 'cylindrical' | 'eac';
export type VrStereo = 'mono' | 'sbs' | 'tb';
export type VrEye = 'left' | 'right' | 'both';
export type VrSampling = 'linear' | 'mitchell' | 'lanczos';

export interface VrMode {
  enabled: boolean;
  geometry: VrGeometry;
  stereo: VrStereo;
  eye: VrEye;
  fov: number;
  roll?: number;
  fisheyeFov: number;
  sampling: VrSampling;
  detected?: boolean;
  source?: string;
  /** What the film was last shown as: switched on again, it is that. */
  last?: { geometry: VrGeometry | ''; stereo: VrStereo | ''; eye: VrEye | '' };
}

export interface VrCamera {
  epoch: number;
  yaw: number;
  pitch: number;
  roll: number;
  fov: number;
}

export type ScreenshotFormat = 'png' | 'jpg' | 'jxr' | 'avif';
export type EndAction = 'pause' | 'close' | 'loop';

/** 全屏时隐藏播放器界面: seconds after the pointer stops, never, or only
 * while the pointer is near the top or bottom edge. */
export type FullscreenHide = 'never' | '1' | '2' | '3' | '5' | 'edge';

/** welcome: a launch page; library: your own shelves; media: media servers first. */
export type HomeStyle = 'welcome' | 'library' | 'media';
/** The sidebar's own entries (lib/sidebarEntries.ts). */
export type SidebarEntry = 'home' | 'servers' | 'history' | 'favorites' | 'downloads' | 'calendar' | 'iptv';

export type DrawerTabId = 'subtitle' | 'audio' | 'hdr-map' | 'hdr-analysis' | 'chapters';

export interface PlayerSession {
  mediaId: string;
  standalone: boolean;
  isRealMpv?: boolean;
  playing: boolean;
  currentTimeSec: number;
  durationSec: number;
  volume: number;
  muted: boolean;
  playbackRate: number;
  audioTrackId: string;
  subtitleTrackId: string;
  audioDelayMs: number;
  audioDevice: string;
  audioDevices: { name: string; description: string }[];
  audioPassthrough: boolean;
  analysisMode: AnalysisMode;
  showTelemetryCard: boolean;
  showBlurayMenu: boolean;
  activeDrawerTab: DrawerTabId | null;
}

export interface MpvTrack {
  id: number;
  type: 'video' | 'audio' | 'sub';
  title: string;
  lang: string;
  codec: string;
  codecDesc?: string;
  profile?: string;
  selected: boolean;
  external: boolean;
  default?: boolean;
  forced?: boolean;
  image?: boolean;
  channels?: string;
  channelCount?: number;
  sampleRate?: number;
  width?: number;
  height?: number;
  fps?: number;
  doviProfile?: number;
  /** What of ours made it: live subtitles or a translation. */
  made?: 'speech' | 'translate';
}

export interface DiscTitleItem {
  playlist: string;
  label: string;
  duration: number;
  chapters: number;
  clips: number;
  main: boolean;
}

export interface BDJStatus {
  ready: boolean;
  jarReady: boolean;
  javaReady: boolean;
  javaHome?: string;
  javaSource: 'builtin' | 'custom' | 'system' | 'none';
  javaVersion?: string;
  jarPath?: string;
  runtimeSizeMb?: number;
}

export interface MpvLiveSnapshot {
  running: boolean;
  loading: boolean;
  title: string;
  path: string;
  mediaId: string;
  serverId: string;
  playing: boolean;
  timePos: number;
  duration: number;
  volume: number;
  muted: boolean;
  speed: number;
  audioId: number;
  subId: number;
  secondarySubId: number;
  audioDelayMs: number;
  subDelayMs: number;
  audioDevice: string;
  /** 音量均衡: "", "on" or "strong". */
  leveling: string;
  /** 声道: "" (as the device says), "stereo", "5.1" or "7.1". */
  channelMode: string;
  /** 独占模式 as set; exclusiveOff: the device refused it, the film plays in shared mode. */
  audioExclusive: boolean;
  exclusiveOff?: boolean;
  /** The A-B loop's points in seconds, -1 for none. */
  loopA: number;
  loopB: number;
  /** When playback stops by itself (ms; 0 or missing: never), or at the file's end. */
  sleepAt?: number;
  sleepEnd?: boolean;
  audioPassthrough: boolean;
  audioDevices: { name: string; description: string }[];
  tracks: MpvTrack[];
  chapters: { title: string; time: number }[];
  chapter: number;
  videoWidth: number;
  videoHeight: number;
  videoCodec: string;
  fps: number;
  bitrateMbps: number;
  /** Bytes a second the cache fills at. */
  netSpeed: number;
  hdrFormat: string;
  primaries: string;
  transfer: string;
  sigPeak: number;
  maxCll: number;
  maxFall: number;
  doviProfile: number;
  doviEl?: string;
  doviElDisabled?: boolean;
  /** Windows' Dolby Vision Extensions map the film and show their own mark. */
  dolbyMapped?: boolean;
  hwdecCurrent: string;
  buffering: boolean;
  cacheEnd: number;
  seeking: boolean;
  eof: boolean;
  error: string;
  hasBlurayMenu: boolean;
  discMenuMode?: boolean;
  discMenuActive?: boolean;
  /** A picture, how far the file itself is turned (degrees) and how far the user turned it (quarter turns). */
  image?: boolean;
  videoRotate?: number;
  imageTurn?: number;
  /** The menu's feature is being handed over to direct playback. */
  discHandoff?: boolean;
  /** This direct playback came from the disc's menu. */
  discFromMenu?: boolean;
  /** Why a disc asked to open in its menu plays directly (蓝光菜单 missing or off). */
  discNotice?: string;
  /** A line to show once (seq tells two apart). */
  notice?: { seq: number; text: string };
  /** Why the 插帧 chosen isn't at work: its program gave up, too little memory is free, or it didn't start. */
  interpOff?: 'stopped' | 'memory' | 'failed';
  /** Why the 影视放大 chosen isn't at work: the card can't, or can't keep up, or the picture is of a kind it isn't made for. */
  nscaleOff?: 'failed' | 'slow' | 'film';
  discPlaylist?: string;
  discTitles?: DiscTitleItem[];
  analysisMode: AnalysisMode;
  analysisOverlays?: AnalysisOverlays;
  splitCompare: boolean;
  /** fit, fill, stretch, original, or a forced ratio ("16:9"). */
  aspectMode?: string;
  /** VR panoramic projection state. */
  vr?: VrMode;
  vrEpoch?: number;
  /** Playing backward. */
  reverse?: boolean;
  /** The automatic performance step-down in use (0/absent: none; 1, 2). */
  /** The film's peak (nits, 0 unknown), the display's peak mpv maps to, and whether it gets HDR. */
  srcPeak?: number;
  targetPeak?: number;
  targetHdr?: boolean;
  /** The selected subtitle can be stretched. */
  subStretchable?: boolean;
  /** The title's logo, shown in place of the title text. */
  logoUrl?: string;
  /** A music file: no picture, the player shows the turntable. */
  audio?: boolean;
  /** An IPTV channel (no timeline); channelId says which. */
  live?: boolean;
  channelId?: string;
  /** Output level (dBFS, about -60..0, updated a few times a second) for the turntable's VU meter; undefined when unknown. */
  audioLevel?: number;
  matchedFonts: { name: string; matched: boolean; path?: string }[];
  startSec: number;
  updatedAt: number;
}

export interface PlayerWindowState {
  fullscreen: boolean;
  transitioning?: boolean;
  maximized: boolean;
  onTop: boolean;
  focused: boolean;
}
/* ---------- Scraping ---------- */

/** A scraping source of the user's own (自定义刮削源). */
export interface ScrapeSource {
  id: string;
  name: string;
  kind: 'metatube' | 'json';
  url: string;
  off?: boolean;
}

export interface MetaPerson {
  name: string;
  role: string;
  imageUrl?: string;
}

/** A file's match (TMDB), with servable image URLs. */
export interface MetaView {
  key: string;
  source: string;
  /** The user's own source: what they call it. */
  sourceName?: string;
  id: number;
  kind: 'movie' | 'tv' | string;
  title: string;
  originalTitle: string;
  year: number;
  releaseDate?: string;
  overview: string;
  tagline: string;
  genres: string[];
  tags?: string[];
  rating: number;
  runtimeMin: number;
  posterUrl?: string;
  backdropUrl?: string;
  logoUrl?: string;
  cast: MetaPerson[];
  season?: number;
  seasonZero?: boolean;
  episode?: number;
  episodeTitle?: string;
  episodeOverview?: string;
  stillUrl?: string;
  locked: boolean;
  studios?: string[];
  directors?: string[];
  officialRating?: string;
  /** An NFO or artwork next to the file was used. */
  local?: boolean;
  /** The user's own data (自定义信息): re-scraping leaves it alone. */
  custom?: boolean;
}

export interface MetaCandidate {
  source: string;
  sourceName?: string;
  id: number;
  kind: string;
  title: string;
  originalTitle: string;
  year: number;
  overview: string;
  posterUrl: string;
  score: number;
}

export interface MetaGuess {
  title: string;
  altTitle: string;
  year: number;
  season: number;
  episode: number;
  kind: string;
  /** The kind comes from a marker (剧场版, S01E02), not a default. */
  kindSure?: boolean;
  /** 0-100: how surely the name names a film or series at all. */
  confidence?: number;
  /** A recording, test clip or hash name: never matched automatically. */
  junk?: boolean;
}

/** The match picker's first search: the file's guess and its candidates. */
export interface MetaSuggestion {
  guess: MetaGuess;
  candidates: MetaCandidate[];
}

/** The user's own data for a file (自定义信息). poster/backdrop: '' keeps
 * the current picture, 'none' removes it, else a URL or a local file path. */
export interface MetaCustom {
  title: string;
  originalTitle: string;
  year: number;
  kind: 'movie' | 'tv';
  season: number;
  episode: number;
  overview: string;
  poster: string;
  backdrop: string;
}

/** Anime4K's presets: Mode A/B/C and the doubled A+A/B+B/C+A. */
export type Anime4KMode = '' | 'a' | 'b' | 'c' | 'aa' | 'bb' | 'ca';

/** 画质增强 (mpv.Enhance). */
export interface EnhanceSettings {
  anime4k: Anime4KMode;
  /** The HQ shader chains (strong GPUs) instead of the fast ones. */
  anime4kHq: boolean;
  /** SDR films expanded on an HDR output; peak in nits, 0 the display's. */
  sdrToHdr: boolean;
  sdrToHdrPeak: number;
  /** HDR films on an SDR output; '' / 0 keep the 画面与 HDR panel's choice. */
  hdrCurve: '' | 'bt.2446a' | 'spline' | 'st2094-40';
  hdrContrast: number;
  hdrHighlights: '' | 'keep' | 'film';
  hdrSaturation: number;
  nvidiaVsr: boolean;
  nvidiaHdr: boolean;
  intelVsr: boolean;
  /** 影视放大 with CB1 NScale: the lighter model or the full one (instead of Anime4K and the cards' own super resolution). */
  nscale: '' | 'fast' | 'full';
  /** 插帧: off, mpv's own in step with the display, AMD's driver or XeSS (twice the film's rate), or NVIDIA AI 插帧. */
  interp: '' | 'motion' | 'amd' | 'xess' | 'nvidia';
  /** How many times the film's rate NVIDIA AI 插帧 makes (4: up to 1080p), and the least mpv's own does. */
  interpRate?: 1 | 2 | 4;
}

export interface GpuAdapter {
  name: string;
  vendor: 'nvidia' | 'amd' | 'intel' | 'other';
  vendorId: number;
  deviceId: number;
  dedicatedMb: number;
}

/** What the 画质增强 panel may offer on this computer. */
export interface EnhanceCaps {
  gpuName: string;
  gpuVendor: '' | GpuAdapter['vendor'];
  adapters: GpuAdapter[] | null;
  anime4k: boolean;
  nvidiaVsr: boolean;
  nvidiaHdr: boolean;
  /** An AMD GPU renders: its driver can interpolate. */
  amdFrc?: boolean;
  /** NVIDIA AI 插帧 is installed and runs on this card. */
  nvidiaInterp?: boolean;
  /** XeSS 插帧 is installed and runs on this card; or it is installed and the card can't. */
  xessInterp?: boolean;
  xessNoCard?: boolean;
  intelVsr: boolean;
  /** Why the hardware features are off, when they are. */
  hwNote: string;
  current: EnhanceSettings;
  /** The extension list (the player's panels offer the downloads of 画面增强 and HDR 分析). */
  extensions: ExtensionItem[] | null;
}

/** What NVIDIA AI 插帧 still needs: the card, and NVIDIA's own libraries (downloaded apart). */
export interface NvidiaInterpStatus {
  supported: boolean;
  driver?: string;
  libraries: boolean;
  version: string;
  size: number;
  licenseUrl: string;
  termsUrl: string;
}

/** The scraping queue's progress since it last went idle. */
export interface ScrapeStatus {
  running: boolean;
  total: number;
  done: number;
  matched: number;
  unmatched: number;
  failed: number;
  current: string;
  lastError?: string;
  /** Failed files (source errors) that can be retried. */
  retryable?: number;
}

/** Writing the NFOs and posters next to the films (saveNfo). */
export interface NfoStatus {
  /** The films matched before it was switched on are being written. */
  running: boolean;
  total: number;
  done: number;
  /** Servers and disks that can't be written to. */
  refused: string[];
}

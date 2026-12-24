# The design kit

Everything in `ios/App/Design`. See it with `ios/scripts/sim.sh run <sim> -gallery` (`-gallery cards|wall|buttons|badges|states|text|rows|icons|colors`, `-accent blue`, `-line`). `ios/DESIGN.md` rules.

## Colours, measures, type

| What | Example |
| --- | --- |
| Surfaces: `.canvas` page, `.raised` card, `.sunken` well, `.control` disc or chip | `.background(.canvas)` |
| Text: `.ink1` title, `.ink2` second line, `.ink3` caption, `.ink4` switched off | `.foregroundStyle(.ink2)` |
| Lines `.hairline`, `.hairlineStrong`; states `.ok`, `.warn`, `.bad` | `.strokeBorder(.hairline, lineWidth: 0.5)` |
| Accent (only selected states and main buttons): `color`, `onColor`, `ink`, `soft`, `control` (system switches) | `@Environment(\.accent) var accent` … `accent.color` |
| Type: `.display .pageTitle .section .label .cardTitle .cardDetail .button` | `Text(verbatim: t).font(.section)` |
| Measures | `Space.margin(sizeClass)`, `Space.l`, `Radius.card` |

## Motion

| What | Example |
| --- | --- |
| Named movements: `.press .quick .glide .layout .fade`; cross-fades with Reduce Motion | `withMotion(.layout) { isOpen.toggle() }`, `.motion(.quick, value: x)` |
| Comes and goes with opacity and blur | `if shown { Card().blurFade() }` |
| Rolling digits | `Text("\(n)").rolling(Double(n))` |
| Haptics | `Haptics.select()`, `.tap()`, `.success()`, `.error()` |

## Icons

| What | Example |
| --- | --- |
| An icon; `size` grows with the text size, without it the icon follows the font. A changed name morphs | `Icon(playing ? .pause : .play, size: 24)` |
| Line icons for a whole subtree (the player) | `.environment(\.iconStyle, .line)` |
| A filled glyph on a disc (play, pause, skip, heart, star, bookmark) | `Icon(.play, style: .solid)` |
| In menus and swipe actions (line icons: a menu paints both tones alike, `.duotone` becomes a blob there; `.solid` is fine for something switched on) | `Label(L("common.play"), icon: .play)` |
| In a tool bar | `Label(L("common.more"), icon: .moreHorizontal, style: .duotone)` |
| In a `Tab` | `Tab(title, image: IconName.home.asset(), value: …)` |
| Seek arrows with 1 to 60 seconds | `SeekIcon(.back, 10, size: 34)` |

A name is missing? Add it to `ios/tools/icons/names.json`, run `node ios/tools/icons/gen.mjs`. They are custom SF Symbols: `.font`, `.foregroundStyle` and `.symbolEffect` work.

## Pictures

| What | Example |
| --- | --- |
| A picture that fills its frame; flat placeholder with an icon; nothing blinks when it is in memory | `RemoteImage(item.posterUrl, icon: .film).aspectRatio(2/3, contentMode: .fit)` |
| A logo or backdrop: no placeholder, not cropped | `RemoteImage(url, mode: .fit, placeholder: false)` |
| Load ahead (cancel the task to stop) | `ImageStore.shared.prefetch(urls, pixels: 360)` |
| The colour of a picture, for a detail page | `await ImageStore.shared.tone(url)` |

## Cards, shelves, walls

| What | Example |
| --- | --- |
| 2:3 card. Optional: `progress`, `watched`, `count` (episodes left), `badges`, `zoom`, `menu:` | `PosterCard(m.name, subtitle: "2024", image: m.posterUrl, watched: m.played, zoom: "films/\(m.id)") { router.push(.detail(m), zoom: "films/\(m.id)") } menu: { … }` |
| 16:9 card | `ThumbCard(e.name, subtitle: "S1 E2", image: e.thumbUrl, progress: 0.4) { play(e) }` |
| 1:1 card (music) | `SquareCard(a.name, subtitle: a.artist, image: a.url) { … }` |
| Only the artwork | `Artwork(image: url, shape: .thumb, progress: 0.4)` |
| Horizontal row; `more:` makes the title a button | `Shelf(L("common.movie"), .poster, items: films, more: { … }) { f in PosterCard(…) }` |
| Wall inside a `ScrollView`; `image:` loads the next rows ahead, `onEnd:` pages | `PosterGrid(items: all, image: { $0.posterUrl }, onEnd: loadMore) { PosterCard(…) }` |
| Heading of a section | `SectionTitle(L("detail.cast"))` |
| Poster grows into the detail page: same id on both sides (the router does the second one) | `.zoomSource("films/\(id)")`, `.zoomDestination("films/\(id)")` |

Subtitle `""` keeps the line's height, `nil` leaves it out: use one or the other for a whole row.

## Badges

| What | Example |
| --- | --- |
| From a media server's streams | `BadgeRow(Feature.of(streams, name: title))` |
| One, in the colour around it (`.white` on a picture) | `Badge(.dolbyVision, size: .small).foregroundStyle(.white)` |
| Made by hand | `Feature.resolution(w, h)`, `Feature.range("hdr10plus")`, `Feature.sound(codec:profile:title:channels:)`, `Feature.ratio(w, h)` |

`feature.title` is the full name for media information.

## Buttons and choices

| What | Example |
| --- | --- |
| Disc: `.small .regular .large`; `.soft .filled .onPicture`; `isOn`, `isBusy` | `RoundButton(.heart, L("nav.favorites"), isOn: fav) { … }` |
| Main action, the others beside it | `PrimaryButton(L("common.play"), icon: .play) { … }`, `SoftButton(…)`; `wide: true` |
| The same look for a `Menu` or link | `.buttonStyle(CapsuleStyle(look: .soft))` with `CapsuleLabel(title:icon:)` |
| Async: spinner, tick, error below | `AsyncButton(L("common.save")) { try await save() }` |
| A few choices, the bed glides | `Segmented($tab, [(0, "剧集"), (1, "相关")])`, `Segmented($v, icons: [(…, …, .grid)])` |
| Choices in a menu | `Menu { MenuChoice(L("browser.sort"), $order, [(.name, "…")]) } label: { … }` |

## Text and states

| What | Example |
| --- | --- |
| 展开全文 only if something is cut | `ExpandableText(overview, lines: 4)` |
| Nothing here | `EmptyState(.server, L("…"), action: L("common.add")) { … }` |
| Loading: nothing for 250 ms, skeleton, fade; errors with a retry | `LoadingContent(state, retry: load) { films in … } skeleton: { ShelfSkeleton() }` with `@State var state: Loadable<[Film]> = .loading` |
| Skeleton pieces | `ShelfSkeleton(shape: .thumb)`, `GridSkeleton()`, `CardSkeleton()`, `Bone(width: 80)` |
| An error in a page | `ErrorLine(message)` |
| A word at the top, above sheets and the player | `Toast.show(L("common.copied"), icon: .check)`, `Toast.error(message)` |
| Turning ring | `Spinner(size: 20)` |
| Views that wrap like words | `FlowLayout(spacing: 8) { … }` |

## Sheets and settings

| What | Example |
| --- | --- |
| A sheet with title and close button | `.sheet(isPresented: $on) { SheetPage(L("…")) { Form { … }.kitForm() } }` |
| A sheet as tall as its content | `.fittedSheet(isPresented: $on) { … }` |
| Rows for `Form`/`List` (then `.kitForm()`) | `SettingsToggle`, `SettingsPicker`, `SettingsLink`, `SettingsValue`, `SettingsSlider`, `SettingsSecret`, `SettingsAction` (`confirm:` asks first), `RowLabel` |
| Subtitles in the style of the settings, on a picture so high | `SubtitleText(text: line, style: model.subtitleStyle, pictureHeight: h)` |

## Shell

| What | Example |
| --- | --- |
| Your screen for a tab or route: one line in `Features/Shell/Screens.swift`; a tab shows once it is in `tabs` | `case .item(let i): DetailScreen(item: i)` |
| Go somewhere | `@Environment(Router.self) var router`, `router.push(.item(film), zoom: "films/\(film.id)")`, `router.sheet = .addServer`, `router.openSettings(.subtitles)` |
| Play | `@Environment(PlayerSession.self) var session`, `session.play(item, in: list)` |
| Try things (debug builds) | `-shell-demo`, `-open myplayergo://settings/subtitles`, `-open "documents:Film.mkv"` |

## Acknowledgements

`ios/App/Resources/Licenses.json`, a list in the order to show; only `name` is required, the row is hidden while the file isn't there:

```json
[{ "name": "AetherEngine", "license": "LGPL-3.0", "url": "https://…", "text": "the whole licence, with \n for line breaks" }]
```

## Data

`@Environment(AppModel.self) var model`: `servers`, `shortcuts`, `pins`, `history`, `isFavorite(id)`, `watched`, `settings` (bindable, saved by itself). iOS-only choices: `Preferences.shared`.

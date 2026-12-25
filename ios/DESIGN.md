# How the iOS app looks, behaves and is built

Rules for everybody who works on `ios/`. The owner settled them; they are not up for debate.

## Structure

| Folder | What |
| --- | --- |
| `ios/backend` | Go module of its own: the desktop app's services (`internal/service`, `internal/vfs` …) as a C archive. `mygo/` stands in for mygo. |
| `ios/Packages/PlayerEngine` | Swift package: the `PlaybackEngine` protocol and its AetherEngine implementation. The only place that imports AetherEngine. |
| `ios/App` | The SwiftUI app. `Core/` bridge, models, stores; `Design/` theme, icons, shared views; `Features/<Name>/` one folder per area. |
| `ios/Tests`, `ios/UITests` | Unit tests, XCUITest flows. |
| `ios/scripts` | Building, dependencies, IPA, install. |
| `ios/patches` | Patches of the dependencies, kept apart (AetherEngine is LGPL). |

Xcode's synchronized folders are used: a new file in `ios/App` belongs to the app without touching the project.

Swift 6 toolchain, Swift 5 language mode with `@MainActor` as default isolation in the app, `@Observable` stores, async/await, SwiftUI first (UIKit where SwiftUI can't). Minimum iOS 26. iPhone first, iPad along with it.

## Text

- Chinese is the first language, English and Traditional Chinese (Taiwanese terms) complete. Every string goes through `L("key")` (tables in `App/Core/Strings`), and says the same as the desktop's `frontend/src/i18n` where that has it.
- Never the middle dot 「·」 as a separator (in either language). Use a gap, a line break, or separate views.
- No text that explains, reassures or describes what happens behind the scenes. A label, a value, an error that says what to do.
- Media information uses full names (Dolby Vision Profile 5, HEVC (H.265), Dolby Digital Plus (E-AC-3) + Dolby Atmos). Short forms only on badges.

## Look

- Tabs on a phone: 主页, 媒体库, 文件, 直播 (with a playlist), 搜索. Icons alone, outlined, the chosen one filled in one tone; never the two-tone ones. The iPad has names.
- The app icon is the brand's own picture (`tools/appicon/gen.swift`), not a drawing of it.
- Tab bar, navigation buttons, menus, sheets: the system's Liquid Glass, never imitated. Lists, search and settings: system controls first.
- Poster wall, detail pages, cards: our own style, no glass on content.
- Player controls: flat capsules and round discs with real blur and a slightly dark base; no bright rims, highlights or drop shadows. The scrubber is a thin line without a knob that thickens while held. A second version with the system's Liquid Glass, chosen by a setting (播放器控制栏：扁平模糊 / 液态玻璃), flat by default.
- Buttons are round: disc and icon. Accent graphite by default; the other accents only for selected states and main buttons.
- Icons: Kubai, outlined everywhere (`Icon(.name)`); filled only what is chosen or switched on, and play, pause and skipping. No two-tone ones. Colour only in the servers' own marks. SF Symbols only where Kubai has none (turning the screen).
- Badges (4K, Dolby Vision, Atmos, DTS:X) look premium.
- Placeholders: one flat colour and an icon. No gradients, no title text. Real artwork first.
- The home shows only what the user added, plus 继续观看. No libraries added by themselves.
- Detail pages: full-bleed and immersive, title logo when there is one, 播放 in one line with the round buttons and no larger than they are high, everything from the leading edge on, ratings with marks in one tone under the title, the choice of sound and subtitles beside the badges and not in a line of its own, people and genres tappable, overview expandable only if it is really cut off, no empty bands.
- Speed, subtitles and audio are separate small cards out of their buttons, not one panel with tabs. Time digits in the interface font (monospaced digits), rolling when seeking. The chapter name shows at the scrubber.
- Full-screen player: no back button without meaning, title as plain text or logo, no shadow bars at top and bottom. HDR10, HDR10+, HLG and Dolby Vision are named for a moment below the buttons at the upper right, in plain words without a plate.
- Subtitle defaults: text grey #BEBEBE, bold, outline and shadow on.
- A wide film lies on its side as soon as it opens, a tall one stands; the button at the lower right turns it. Back on the pages the phone is as it was before.
- The player grows out of what was touched and goes back into the bar. The bar closes with its x or a swipe to either side.
- Posters, files in a folder, 继续观看 and the history open the page first; the play button, or the mark on a picture, plays. Music plays at once. End of playback: pause.

## iPhone Duo

- Bars stand at the side by themselves (outer screen, inner one lying): each side has its own room, never one number for both. Pictures go under the bars, words and buttons don't.
- `Design/Fold.swift` knows the fold and the camera. Nothing to touch or read lies in the fold while it is bent. Grids have an even number of columns on the inner screen.
- The player on a table: the film above the fold, all controls and cards below it, and they stay. Like a book: the film goes across, controls and cards in the half beside the bars, subtitles in the other. The same controls in every pose.
- The turning button is only where the app can turn the picture: not on the inner screen, not beside another app.
- One "…" beside the side bar: a page's own actions go into the system's overflow menu (`MoreItem`).

## Motion

- EVERY change of state is animated, simple, not showy, and nothing jumps in height. Selection backgrounds glide to the new place (`matchedGeometryEffect`). Player controls fade with opacity and blur, they never slide. Respect Reduce Motion of iOS (cross-fade instead); the app has no switch of its own for it.
- No skeleton for loads under 250 ms; slower ones fade in with the layout of the real content, and the content comes in at the same places, only by light. Lists that didn't change aren't redrawn.

## Honesty

- No placeholder screens and no buttons that do nothing: what isn't finished is left out and listed in `PROGRESS.md`.
- No hidden retries. An error reaches the user in plain words.
- Passwords and tokens never reach a log.
- What the simulator can't show is marked 待真机.

## Working here

- Never touch `frontend/`. Shared Go code changes as little as possible, each in a commit of its own, with no change for Windows and macOS.
- Simulators of our own (`MPG-iOS-*`), build output only in `ios/build`. Never kill processes by a broad name, nothing installed system-wide.

# watchdog: UI rework for Android and Linux, plan (scope approved)

Status: owner answers recorded (section 9). **M0 done:** baseline `dart analyze` clean, 1,009 tests passed, 5 skipped; temp-folder fix committed on `ui-rework` as `d3da067`. Everything after M0 comes from code reading and has not been built. Paths are relative to `/home/mhm/Projects/watchdog`; paths without a top folder are under `lib/features/`.

## 0. Verdict and verified disputes

**Verdict:** one adaptive YouTube-style presentation for Android and Linux. Window size picks the layout, input type picks the interactions. Old screens are rewritten in place (same class names, files and widget keys where possible) or deleted as each is replaced; there is never a second UI. Providers, data and `PlayerSession` are reused. No new packages, schema change, `Repository` or `PlatformApi` change.

| Dispute | Finding | Ruling |
|---|---|---|
| Layout by platform or size | The manifest keeps the activity on rotation (`AndroidManifest.xml:25`); a phone in landscape is wider than 640 | Size picks layout, with a phone rule (touch and shortest side < 600 is always compact) |
| How to know the input type | `Theme.of(context).platform` is android under test unless a variant is set, and works for standalone widgets. `dart:io Platform.isLinux` is true under test | Android = touch, Linux = pointer, read from the theme. `Platform` never gates UI |
| Linux `/tmp` deletion bug | Fixed by `lib/platform/app_dirs.dart` (`appCacheDir()`) | Done (M0). New player code uses it |
| Nested content navigator on Android | System back reaches only the root navigator. `showModalBottomSheet` defaults to the nearest navigator, so sheets would sit under the bottom bar | One content navigator wrapped in `NavigatorPopHandler`; every sheet and dialog on the root navigator |
| Existing page pushes | Pages push and `popUntil(isFirst)` on `Navigator.of(context)` (`tmdb_block.dart`, `file_actions_sheet.dart` toast) | Unchanged: they land on the content navigator. Only chrome and demo mode need `ShellNav` |
| Sheet call sites | 9 `showModalBottomSheet` calls in 8 files; 3 pass `useSafeArea: true` | One adaptive helper that forwards the flags |
| Miniplayer | Session lives in widget state (`player_screen.dart`) | Next round (owner) |
| Embedded watch page | Every playback entry ends in `PlayerLauncher.openPlaylist` | Feasible: the title page owns the session and claims plays of its own title |
| Data layer | Grids, related titles and suggestions compose from `browse`, `countTitles`, `search`, `searchPeople`, `tmdbInfo` | No data-architect package |
| Parallel agents | `app.dart` imports every screen. `title_tile.dart` imports the title and player chain, and that chain imports it back; Downloads and Settings reach it through `update_flow.dart` | One shared tree; hub files frozen; waves ordered by imports; app-level tests only when no other writer is active (section 6) |
| Existing tests | 10 files find `NavigationBar`. `useTallView` is 800x1800 and the default view is 800x600: both would become the rail layout | Compact keeps Material `NavigationBar`; the lead narrows test views while the old UI is still in place |

CLAUDE.md's "cmake not installed" toolchain note is stale: `mise.toml` pins cmake 3.31.

## 1. Breakpoints and input

| Chrome | When (logical window size) | Navigation |
|---|---|---|
| compact | width < 640, **or** touch and shortest side < 600 (any phone, portrait or landscape) | bottom `NavigationBar`, four destinations; hidden while a pushed page is shown |
| rail | otherwise, width 640-1199 | top bar 56 + rail 72 |
| guide | otherwise, width >= 1200 | top bar 56 + guide 240 (collapsible, remembered), categories listed |

- Height < 500: top bar 48, compact bottom bar 56, guide scrolls, player height capped.
- Poster grid is chosen by **content** width, cards always 2:3:

| Content width | Min card | Padding / gap | Typical columns |
|---|---|---|---|
| < 600 | 112 | 12 / 8 | 2 at 360, 3 from 392 |
| 600-959 | 150 | 20 / 12 | 3-5 |
| >= 960 | 168 | 24 / 16 | 5-11, content capped at 2100 and centred |

`columns = max(2, floor((W - 2*pad + gap) / (min + gap)))`; card height = width x 1.5 + a text block scaled by `textScaler`. At 1280 on Linux this gives 5 columns of about 186 px (today 3 of about 408).

| Interaction | Touch (Android, any size) | Pointer (Linux, any size) |
|---|---|---|
| Pickers (category, filters, actions, Fix match, tracks, subtitle style, index, languages) | bottom sheet (max 640 wide on tablets) | centred dialog, max 560 (Fix match, index 640) |
| Secondary actions | long-press, overflow button | right-click, Menu key, overflow button |
| Refresh | pull to refresh | button, F5 |
| Player | today's gestures | hover controls, click, wheel |

## 2. Screens

### 2.1 Matrix

| Screen | compact | rail | guide |
|---|---|---|---|
| Home | own header (name, BDIX, search icon), index banner, chips, Continue watching rail, endless 2-3 column grid | top bar, chips, rail, grid | same, more columns |
| Continue watching, See all | grid page with `AppBar` | heading + grid | same |
| Search | field, one scrolling filter row, actor strip, result rows | field in top bar, wrapped filters, grid | same |
| Title / watch | player slot pinned at top, rest scrolls under it | one column below content 1000, two from 1000; guide hidden, menu opens a drawer | two columns, side `clamp(0.28w, 360, 420)`, cap 1750; theater (pointer) |
| Downloads | `DownloadTile` list | rows with columns from content 760 | same, cap 1100 |
| Settings | hub list, pages push | two panes from content 840 | 280 list + page (cap 680) |
| Index state | banner under the header | chip in top bar | chip with count |
| First run / offline | `LibrarySetupView`, `OfflineCard` | centred | centred |

### 2.2 Home

Phone portrait:
```
+-----------------------------------+
| watchdog          (BDIX online) Q |
| [==== Indexing 12,400 / ~39,600 ] |
| (All)(Movies)(Series)(English)> v |
| Continue watching         See all |
| +--16:9---+ +--16:9---+ +--16:    |
| |  [post] | |  [post] | |  [po    |
| +==--42m--+ +====-12m-+ +=        |
| Recently added            Added v |
| +-------+  +-------+  +-------+   |
| |  2:3  |  |  2:3  |  |  2:3  |   |
| |  1080p|  | Series|  |     4K|   |
| +-------+  +-------+  +-------+   |
| Two-line   Title    :  Title    : |
| English · 2021                    |
+-----------------------------------+
|  Home    Search  Downloads  Setup |
+-----------------------------------+
```
(The fourth destination is labelled Settings; it is shortened only in the drawing.)

Wide (guide, pointer):
```
+------------------------------------------------------------------------------+
| [=] [<] watchdog      [ Search titles, actors           / ]  [idx] [BDIX] [R] |
+-----------+------------------------------------------------------------------+
| Home      | (All) (Movies) (Series) (English) (Hindi) (Anime) (WWE)    [ v ] |
| Search    | Continue watching                               < >    See all   |
| Downloads2| +-16:9-----+ +-16:9-----+ +-16:9-----+ +-16:9-----+              |
| Settings  | +==----42m-+ +====--12m-+ +=-----1h--+ +===---8m--+              |
| --------- | Recently added                                    Sort [Added v] |
| Categories| +-----+  +-----+  +-----+  +-----+  +-----+                      |
| English   | | 2:3 |  | 2:3 |  | 2:3 |  | 2:3 |  | 2:3 |                      |
|   14,832  | +-----+  +-----+  +-----+  +-----+  +-----+                      |
| Hindi ... | Two-line title, "Category · 2021", overflow      (endless)       |
+-----------+------------------------------------------------------------------+
```
- Card: poster, quality/Series badge bottom-right, 2-line title, "category · year", overflow button. Hover adds a border (Box) or lift (Rounded) and a play overlay. TalkBack reads the card as one node plus a labelled overflow button.
- Continue watching card is 16:9 (dimmed stretched poster behind a sharp centred one, progress bar); tap or click plays at once, as today.
- Chip "All": rail plus the endless "Recently added" feed (replaces today's 12 items + See all). Movies, Series or a category: one filtered endless grid with the three `BrowseSort` orders. The trailing chip button (key `home-category`) opens today's searchable `CategorySheet`.
- Touch keeps pull to refresh and "No titles. Pull down to index."; pointer gets the button, F5 and matching text.

### 2.3 Title / watch page

A title click or tap opens the page and **waits for Play**: a preview, with no `Player` created. Resume cards and "Play" menu items start at once.

Phone portrait:
```
+-----------------------------------+
| <     backdrop / poster           |  pinned player slot, 16:9, under the
|           [ > Resume ]            |  status bar; plays inline after Play
| ----o-------------      [CC][ ][] |
+-----------------------------------+
| Show name                         |  everything below scrolls
| S2 · Episode 3 · Title            |
| (Resume)(Download)(External)(Co > |  action chips, one scrolling row
| 2021 · *7.9 · 48 min · 1080p      |
| Overview, two lines ...more       |
| genres  ·  cast (o)(o)(o) >       |
| Episodes          Autoplay [on]   |
| (Season 1)(Season 2)(Specials)    |
|  1 [thumb] E01                  : |
|  2 [thumb] E02 =====            : |
| More like this   [2:3][2:3][2:3]> |
+-----------------------------------+
```
Wide, two columns:
```
+------------------------------------------------------+-----------------------+
| [=] [<] watchdog   [ Search ]          [idx] [BDIX]                          |
+------------------------------------------------------+-----------------------+
| +--------------------------------------------------+ | (Season 1)(Season 2)  |
| |     preview [> Resume]    or    video            | | 3 / 10   Autoplay [on]|
| | [>][>|][vol--o] 12:04/45:10     [CC][set][T][F]  | |  1 [thumb] E01     :  |
| +--------------------------------------------------+ |  2 [thumb] E02 ===    |
| Show name · S2 · Episode 3                           | >3 [thumb] playing    |
| [Resume][Download][External][Copy][Watched][Fix]     |  (own scroll)         |
| meta, overview (line <= 720), genres, cast           | movies: versions if   |
| More like this  [2:3][2:3][2:3][2:3]                 | > 1, then related     |
+------------------------------------------------------+-----------------------+
```
- Pressing Play or an episode plays in the page. Playing another title (related card, menu) replaces the page.
- **The player slot is never inside a lazy list or sliver** (pinned, or in a non-lazy `SingleChildScrollView`), otherwise scrolling would dispose the session. Pull to refresh wraps only the part under it.
- Season selector: chips as today. **Touch keeps today's behaviour** (opens on the first season); pointer opens on the resume season.
- "More like this": same kind, year within 5, one pool per TMDB genre (up to 3; category as fallback) read at a title-id-seeded offset, ranked by shared genres, year distance and a seeded tie-break; excludes self, max 24.
- Ad-hoc local files (downloads without a title) show the player and the queue (`PlaylistView`) only. File loading, error and empty rows (`files_state.dart`) sit where episodes would.

### 2.4 Existing features after the rework

| Feature | Where | Guarded by |
|---|---|---|
| In-app updates | Settings > Updates, daily check from `AppShell`, dialogs on root | `update_flow_test` |
| TMDB key, details, filters, actor search, Fix match | Settings, title page, filter bar, actor strip | `tmdb_*` tests |
| Storage controls | Settings > Library | `storage_ui_test` |
| Downloads, `Movies/watchdog` | Downloads tab, "View" toast | `new_ui_test`, platform tests |
| External player, copy link, mark watched | title and card menus, episode menu, action chips, player error card | `series_test`, `player_error_card_test` |
| Track and subtitle sheets, hardware decoding fallback | player buttons, adaptive panel; session logic untouched | `track_sheet_test`, `decoder_recovery_test` |
| Android back, player lifecycle | section 3 | shell and player tests, phone check |
| TalkBack | existing tooltips and `Semantics` kept; new cards and chips labelled | semantics assertions in new tests |
| Themes (Light, Dark) | tokens only, no hard-coded colours or radii; pill shape only (Box and Rounded were merged into one pill look after the first owner test) | `palettes_test`, size matrix in both palettes |

## 3. Navigation, back, player lifetime

```
MaterialApp                                root navigator: sheets, dialogs, menus, M1 player
 AppShell (init hooks unchanged)
  ShellFrame = Scaffold( IndexEvents( chrome by size, NavigatorPopHandler(content Navigator) ) )
                                           content first route = the one IndexedStack
```
- The tree has the same shape at every size and in fullscreen (hidden chrome is zero-sized). Rotating, resizing or tiling never remounts tabs, scroll, search text or video.
- The outer `Scaffold` is required: it keeps toasts above the bottom bar and stops the four tab Scaffolds each showing the same SnackBar `Hero`.
- compact: each page brings its own header or `AppBar`, as today; pushed pages cover the whole window. rail/guide: the shell's top bar stays and pages use `PageScaffold` (heading row instead of `AppBar`).
- Rail or guide click: pop content to root, switch tab. A category click also selects that Home chip.
- **Android back** (button and gesture): open sheet or dialog; then fullscreen (page `PopScope`); then content pop; at root it leaves the app, as today.
- Pointer back: top-bar or `AppBar` arrow, Alt+Left, mouse back, Esc.
- Fullscreen safety: `ShellNav.goTab/back` leave fullscreen first; the title page's `PopScope` turns back into "leave fullscreen"; a navigator observer clears `shellFullscreenProvider` and system UI when a `/title` route is popped, removed or replaced (deferred, never from `dispose` directly).
- Esc order: menu or dialog; fullscreen; theater (only on a title page at content >= 1000); focused search field handles its own; back.

| Event | M1 (browsing) | M2 (watch page) |
|---|---|---|
| Play | today's `PlayerScreen`, pushed on the **root** navigator | plays in the title page |
| Rotate / resize | video survives (existing GlobalKey) | one GlobalKey moves the player between pinned, one column, two columns, theater, fullscreen |
| Episode switch, autoplay next, completion | n/a | after the progress flush, `titleDetail` and `continueWatching` are invalidated, so ticks, bars and Resume stay current |
| Leave page (back, nav click, search submit, genre or cast chip, TMDB hint) | n/a | flush and dispose; invalidate after `dispose()` completes, through a `ProviderContainer` captured in `initState` |
| Another title from the page | n/a | `close()` awaited, then replace; a new session also awaits any running disposal |
| `play()` future | completes when the player closes | completes once the load is queued or the route pushed; later `ref` use guarded by `context.mounted` |
| Sheet or dialog open | n/a | playback continues |
| Typing in search | at root: live after 250 ms | on a pushed page (top bar): suggestions only; Enter navigates, so a keystroke never kills playback |
| External player | unchanged | in-app session pauses and flushes first |

### 3.1 M1 player note
`PlayerScreen` is not redesigned in M1. Two edits only (lead, C1): push on the root navigator, and on pointer cap the narrow-layout video height with `cappedVideoHeight` (it overflows at 800x400 today).

### 3.2 Android player changes (M2)
- Preview creates no `Player`. `InlinePlayer` creates the session on Play and owns it; it takes over from `PlayerScreen` the settings load, `appCacheDir()`, `clearPlayerTemp`, hwdec and subtitle-style callbacks, and the lifecycle flush on any non-resumed state.
- Background and screen-off: the `Video` widget already pauses (`pauseUponEnteringBackgroundMode` default) and manages the wakelock (`wakelock: true`); keep both. The subtitle file picker backgrounds the app, so playback pauses, as today.
- Orientation: today every Android player locks portrait. New: only **phones** lock portrait, while a session exists and not in fullscreen. The lock is a counted hold (`PlayerSystemUi.holdPortrait`), because a replaced page is disposed after its successor starts. Preview rotates freely; tablets rotate freely.
- Fullscreen: `defaultEnterNativeFullscreen` (immersive sticky + landscape); exit uses `defaultExitNativeFullscreen` (restores bars, frees rotation) and re-applies a held lock. Every exit path goes through one method: button, back, error-card Close, page removal, `dispose`.
- No `AppBar` on a compact title page: the slot sits in `SafeArea(bottom: false)` on black with a back button over preview and controls.
- Gestures (`player_gestures.dart`) stay on touch only: brightness and system volume drags, seek drag, double-tap, hold 2x. Brightness resets when the layer is disposed, so the GlobalKey must keep it alive across layouts. The slot is outside the scrollable, so drags never fight pull to refresh.
- Track and subtitle sheets open on the root navigator over immersive mode; `useSafeArea` stays.
- Downloads playback (`PlayerLauncher.openLocal`) opens the same page with the local queue.

## 4. Keyboard, mouse and touch

Shortcuts are registered on both platforms and work wherever there is a keyboard.

| Scope | Input | Action |
|---|---|---|
| Global | `/`, Ctrl+K; Ctrl+1..4 | focus search; Home, Search, Downloads, Settings |
| Global | Ctrl+B; `?`, F1 | collapse guide / open drawer; shortcut help |
| Global | F5, Ctrl+R | title page: reload files; elsewhere: refresh library |
| Global | Alt+Left, Esc, mouse back | back |
| Search box | Up/Down, Enter, Esc | pick suggestion, submit, close/clear |
| Grids, lists | Tab, arrows, Enter; Shift+Enter | move, open; play/resume |
| Player (M2), page-wide | K; J / L; M; F; T | play/pause; 10 s; mute; fullscreen; theater |
| Player (M2), page-wide | Shift+N / Shift+P; 0-9; `<` `>`; C | next/previous; seek percent; speed; subtitles |
| Player (M2), page or video focused only | Space; Left/Right; Up/Down; Home/End | play/pause; 5 s; volume; start/end |
| Pointer on video | move; click; double-click; wheel | controls (cursor hides after 3 s); play/pause; fullscreen; volume in fullscreen only |
| Touch on video | tap; double-tap; drags; hold | controls; +-10 s or play/pause; brightness, volume, seek; 2x |
| Rails | pointer: hover arrows, Shift+wheel; touch: swipe | scroll; a vertical wheel always scrolls the page |

Rules: unmodified keys are ignored while a text field has focus; toggles ignore key repeat. Space, arrows, Home and End reach the player only when the page or the video has focus. Desktop volume is persisted; on Android the system media volume stays in charge.

Menus (same list for long-press, right-click and overflow): title (Open, Play/Resume, External player, Download for movies, Copy link); episode or file (today's `file_actions_sheet.dart` actions, including "Play from here" and "Mark watched"); resume card (Resume, Open title, Mark watched); download (Play, External, Remove, Pause/Resume/Cancel; pointer adds Show in folder, Copy path).

## 5. Shared contract (lead writes first; frozen during waves)

C1, before M1. Everything is fully implemented except `TopSearch`; `ShellFrame` starts as today's `Scaffold` + `IndexedStack` + `NavigationBar`, so the app is unchanged at G0.
```dart
// lib/core/layout/adaptive.dart
enum Chrome { compact, rail, guide }
bool isPointer(BuildContext c);                        // Theme.of(c).platform is linux, macOS or windows
Chrome chromeFor(Size window, {required bool pointer});
Chrome chromeOf(BuildContext c);                       // MediaQuery size + isPointer
bool isPhone(BuildContext c);                          // !isPointer && shortestSide < 600
double cappedVideoHeight(double width, double height); // min(width*9/16, height*0.6)
abstract final class Dim { static const compactMax = 640.0, phoneShortSide = 600.0, guideMin = 1200.0,
  topBar = 56.0, shortTopBar = 48.0, guide = 240.0, rail = 72.0, twoColumn = 1000.0, sideMin = 360.0,
  sideMax = 420.0, contentMax = 2100.0, watchMax = 1750.0, listMax = 1100.0, prose = 720.0,
  settingsSplit = 840.0; }
class PosterGridSpec { final int columns; final double cardWidth, gap, padding, mainExtent;
  static PosterGridSpec of(double contentWidth, TextScaler scaler); SliverGridDelegate get delegate; }
// lib/core/ui/adaptive_panel.dart   touch: sheet with today's flags; pointer: dialog; both on root
Future<T?> showAdaptivePanel<T>(BuildContext c, {required WidgetBuilder builder,
  bool isScrollControlled = false, bool useSafeArea = false, double maxWidth = 560});
// lib/core/ui/actions_menu.dart
class MenuAction { const MenuAction(String label, IconData icon, VoidCallback? onSelected,
  {String? detail, bool destructive = false}); }
Future<void> showActions(BuildContext c, List<MenuAction> actions, {Offset? at}); // sheet or popup
class ContextMenuRegion { required List<MenuAction> Function() actions; required Widget child; }
// lib/core/ui/hover_frame.dart, horizontal_rail.dart, page_scaffold.dart
class HoverFrame { required VoidCallback onTap; required Widget Function(BuildContext, bool hovered, bool focused) builder; }
class HorizontalRail { required int itemCount; required IndexedWidgetBuilder itemBuilder; required double itemWidth, height; double gap = 12; }
class PageScaffold { required String title; List<Widget> actions = const []; required Widget body; } // compact: AppBar
// lib/core/ui_prefs.dart   (ui_prefs.json in the app support dir)
class UiPrefs { final bool guideCollapsed, theater; }
final uiPrefsStoreProvider; final uiPrefsProvider;     // setGuideCollapsed(bool), setTheater(bool)
// lib/features/shell/shell_nav.dart
const titleRouteName = '/title';
class ShellNav { GlobalKey<NavigatorState> get content; NavigatorObserver get observer;
  ValueListenable<({bool canPop, String? top})> get route; void goTab(int tab); void back(); }
final shellNavProvider; final shellFullscreenProvider; // true: shell hides all chrome
// lib/features/shell/shell_frame.dart            ownership passes to A1
class ShellFrame { required List<Widget> tabs; required Widget topSearch; }
// lib/features/home/home_filter.dart             works beside selectedCategoryProvider
final homeKindProvider;                                // TitleKind?
void pickHomeChip(WidgetRef ref, {int? categoryId, TitleKind? kind});   // sets one, clears the other
// lib/features/search/search_query.dart
final searchQueryProvider;                             // set(String)
final searchFocusProvider;                             // int tick: request()
// lib/features/index/ui/refresh_library.dart     moved out of home_screen.dart
Future<void> refreshLibrary(BuildContext c, WidgetRef ref);
// lib/features/search/ui/top_search.dart         stub (empty box) until A3; injected by app.dart
class TopSearch { const TopSearch(); }
// browse/ui/title_tile.dart                      lead adds: TitleTile({..., Widget? trailing})
// Signatures built inside packages (their importers run in later waves)
class TitleCard { const TitleCard(MediaTitle title); }                                    // A2
class PagedTitleGrid { required Future<List<MediaTitle>> Function(int offset, int limit) loader;
  Object? refreshToken; /* refresh in place, keep scroll */ List<Widget> headers; String query;
  bool rowsOnCompact; void Function(int count, bool done)? onLoaded; String emptyText; }  // A2
List<MenuAction> titleMenu(BuildContext c, WidgetRef ref, MediaTitle t);                  // A2
class SearchSuggestions { List<MediaTitle> titles; List<PersonHit> people; }              // A4
final searchSuggestionsProvider;   // FutureProvider.autoDispose.family<SearchSuggestions, String>
```
C1 edits to existing files (lead only): `lib/app.dart` (uses `ShellFrame`), `lib/main.dart` (prefs store), `lib/core/theme/app_theme.dart` (rail, drawer, menu, tooltip, scrollbar themes; Box radius 0), the 9 sheet calls to `showAdaptivePanel` (`search/ui/facet_sheet.dart`, `home/ui/category_picker.dart`, `index/ui/index_sheet.dart` whose `Center` must not stretch a dialog, `title/ui/file_actions_sheet.dart`, `title/ui/tmdb_match_sheet.dart`, `settings/ui/playback_page.dart`, `settings/ui/tmdb_page.dart`, `player/ui/track_sheet.dart` twice), `home/ui/home_screen.dart` (`refreshLibrary`), `browse/ui/title_tile.dart` (`trailing`), `player/player_launcher.dart` (root navigator), `player/ui/player_screen.dart` (3.1), `downloads/downloads_providers.dart` (`activeDownloadCountProvider`), `lib/tmdb/tmdb_images.dart` (`w342`).

C1 test work (lead, applied while the old UI still renders, so G0 stays green): `test/ui/fakes.dart` (`useTallView` becomes 600x1800; new `usePhoneView` 400x800; `FakeRepository` honours `kind`, `genreIds`, `sort` and implements `countTitles`); every app-booting test that relies on the default 800x600 view calls `usePhoneView`; new `test/adaptive/harness.dart` (`pointer` = `TargetPlatformVariant.only(TargetPlatform.linux)`, view sizes), `layout_test.dart` (chrome rules including phone landscape, grid math), `panel_test.dart` (touch: sheet flags, root navigator, top padding at the three safe-area sites; pointer: dialog).

C2, before M2. `playback_scope.dart`, `system_ui.dart` and `PlayerHandle` are complete; only `InlinePlayer` is a stub. Nothing existing changes.
```dart
// lib/features/player/playback_scope.dart
abstract interface class PlaybackHost {          // the title page
  bool accepts(Playlist p);                      // same titleId (> 0), or its own local queue
  Future<void> play(Playlist p); Future<void> pause(); }
class PlaybackScope extends InheritedWidget { static PlaybackHost? maybeOf(BuildContext c); }
final playerDisposalProvider;                    // chains disposals; a new session awaits the chain
// lib/features/player/system_ui.dart
abstract interface class PlayerSystemUi {
  Future<void> fullscreen(bool on);              // media_kit_video default enter/exit, keeps held lock
  VoidCallback holdPortrait(); }                 // counted; the last release frees rotation
final playerSystemUiProvider;                    // tests record calls
// lib/features/player/ui/inline_player.dart
abstract interface class PlayerControl { Future<void> load(Playlist p); Future<void> pause();
  Future<void> close(); KeyEventResult onKey(KeyEvent e); }
class PlayerHandle extends ChangeNotifier {
  PlayerHandle({Playlist? initial, required VoidCallback onProgressSaved});
  Playlist? get requested;                       // null = preview
  void attach(PlayerControl c); void detach(PlayerControl c);
  Future<void> play(Playlist p); void playIndex(int i); Future<void> pause();
  Future<void> close();                          // idempotent; flush + dispose, then onProgressSaved
  void progressSaved(); KeyEventResult onKey(KeyEvent e); ValueNotifier<SessionState?> get state; }
class InlinePlayer extends ConsumerStatefulWidget { required PlayerHandle handle;
  required bool fullscreen; required ValueChanged<bool> onFullscreen;
  bool theater = false; ValueChanged<bool>? onTheater; MediaTitle? title; }
final inlinePlayerBuilderProvider;               // tests substitute a fake: media_kit never created
// PlayerSession additions (B1; existing members keep their signatures)
Future<void> load(Playlist p); Future<void> pause(); void setAutoplayNext(bool on);
ValueNotifier<int> get progressEpoch;  double? initialVolume /* ctor; null = today */;
// B2: TitleScreen({required int titleId, Playlist? autoplay}); TitleScreen.local(Playlist queue);
```
`pause()` is a hold: it cancels a next/skip countdown, and a queued, booting or software-retry start opens paused (or not at all) until the user presses play.

## 6. Work packages

| Step | Slot 1 | Slot 2 | Starts after |
|---|---|---|---|
| M0: baseline, WP0 | **done** (`d3da067`) | | |
| C1, gate G0 | lead alone; analyze + full suite | | now |
| Wave 1 | A1 shell | A4, then A5 | G0 |
| Wave 2 | A2 cards + Home | A6 settings | wave 1 (Settings imports A5's `update_flow.dart`) |
| Wave 3 | A3 search, alone | | wave 2 (imports A2's grid and A4) |
| **G1 (M1)** | lead, then qa-reviewer; **local commit**; owner tries Linux and the phone | | wave 3 |
| C2, gate G1b | lead alone; analyze + full suite | | owner go-ahead |
| Wave 4 | B1 player, alone | | G1b |
| Wave 5 | B2 title/watch page, alone | | wave 4 |
| **G2 (M2)** | lead, then qa-reviewer; owner review | | wave 5 |

**Shared-tree safety.**
- Frozen hubs during M1 after C1: `browse/ui/title_tile.dart`, everything under `title/` and `player/`, `home/ui/bdix_pill.dart`, `index/ui/index_banner.dart`, `index/ui/index_notices.dart`, `index/ui/index_sheet.dart`.
- In waves 1 and 2 an agent runs only tests whose imports never reach the other slot's files: its own `test/adaptive/**` tests that pump its widget directly (A1 injects fake tabs and a fake search box), and listed standalone tests. Anything importing `lib/app.dart` is edited by its owner but run by the lead after both slots stop; failures go back to that owner one at a time. Solo waves run their own app-level tests.
- Between waves the lead runs analyze and the full suite. Red is allowed only in test files owned by a later wave; G0, G1, G1b and G2 are fully green.
- Old widgets: A2 deletes `home/ui/recent_grid.dart` (`PosterCell`, `posterGridSliver`, `AllTitlesScreen`), `CategoryButton` and Home's `_SearchBar`; `ContinueRow`, `ContinueAllScreen`, `ResumeCard`, `CategorySheet` are rewritten in place. A3 deletes `browse/ui/paged_title_list.dart` (its last importer is Search). B2 deletes `player/ui/player_screen.dart` and replaces the bodies of `TitleScreen`, `SeriesView`, `TitleHeader`. `TitleTile`, `Poster`, `PosterBadge` stay.

These rows override the broader areas in `.claude/agents/`. Existing test files are listed under the one package that owns them in that wave.

| WP (agent) | Exclusive files | Existing tests owned | New tests |
|---|---|---|---|
| A1 shell (ui-builder) | `shell/shell_frame.dart`, `shell/top_bar.dart`, `shell/side_nav.dart` (rail, guide, drawer), `shell/shortcuts.dart`, `shell/shortcut_help.dart`, `index/ui/index_status_chip.dart` | `test/app_test.dart` | `test/adaptive/shell_test.dart` |
| A4 suggestions (search-engineer) | `search/search_suggestions.dart` (8 titles, 4 people) | none | `test/search/suggestions_test.dart` |
| A5 downloads, platform (platform-integrator) | `downloads/ui/downloads_screen.dart`, `update/ui/update_flow.dart` (dialog width cap on wide windows; APK size shown only when `canInstallHere`), `lib/platform/reveal.dart`, `linux/runner/my_application.cc` (min 360x480; leave `main.cc` alone) | `test/update/update_flow_test.dart` | `test/adaptive/downloads_test.dart`, `test/platform/reveal_test.dart` |
| A2 cards, Home (ui-builder) | `home/ui/home_screen.dart`, `home/ui/chip_bar.dart`, `home/ui/continue_row.dart`, `home/ui/category_picker.dart`, `home/ui/recent_grid.dart`, `browse/ui/title_card.dart`, `browse/ui/title_grid.dart`, `browse/title_actions.dart` | `test/ui/index_ui_test.dart`, `test/ui/series_test.dart` (continue-watching cases), `test/ui/app_image_test.dart` | `test/adaptive/home_test.dart` |
| A6 settings (ui-builder) | `settings/ui/settings_screen.dart`, `settings_widgets.dart`, `appearance_page.dart`, `theme_section.dart`, `playback_page.dart`, `library_page.dart`, `storage_block.dart`, `tmdb_page.dart`, `updates_page.dart`, `about_page.dart` | `test/ui/settings_test.dart`, `settings_home_test.dart`, `settings_helpers.dart`, `storage_ui_test.dart`, `tmdb_settings_ui_test.dart` | `test/adaptive/settings_test.dart` |
| A3 search (ui-builder) | `search/ui/search_screen.dart`, `search/ui/search_field.dart`, `search/ui/top_search.dart`, `search/ui/filter_bar.dart` (`wrap` parameter), `search/ui/facet_sheet.dart`, `search/ui/people_strip.dart`, `browse/ui/paged_title_list.dart` | `test/ui/ui_test.dart`, `new_ui_test.dart`, `tmdb_search_filters_test.dart`, `tmdb_search_poster_test.dart` | `test/adaptive/search_test.dart` |
| G1 (lead) | integration; `demo/ui/demo_mode.dart` (today pushes from the shell; push on `ShellNav.content`) | | `test/adaptive/palette_test.dart` |
| B1 player (player-engineer) | `player/ui/inline_player.dart`, `player_controls.dart` (`SeekBar` moves here), `player_keys.dart`, `player_overlays.dart`, `player_gestures.dart`, `track_sheet.dart`, `playlist_view.dart`, `player_error_card.dart`, `player_screen.dart` (extraction only, keeps working), `player/player_session.dart`, `player/domain/boot_queue.dart`, `player/player_providers.dart` (`setVolume`), `player/domain/player_settings.dart` (nullable volume) | `test/player/playlist_view_test.dart`, `track_sheet_test.dart`, `player_error_card_test.dart`, `settings_test.dart` | `test/player/inline_player_test.dart`, `boot_queue_test.dart` |
| B2 title/watch (ui-builder) | `title/ui/title_screen.dart`, `series_view.dart`, `file_tile.dart`, `title_header.dart`, `tmdb_block.dart`, `tmdb_match_sheet.dart`, `files_state.dart`, `file_actions_sheet.dart`, `title/ui/episode_panel.dart`, `title/ui/related.dart`, `title/related_providers.dart`, `title/series_state.dart`, `browse/ui/title_tile.dart` (route name), `player/player_launcher.dart`, `player/ui/player_screen.dart` (delete) | `test/ui/title_files_ui_test.dart`, `tmdb_title_ui_test.dart`, `series_test.dart`, `ui_test.dart` and `new_ui_test.dart` (title and player cases), `player_launcher_test.dart` | `test/adaptive/watch_test.dart`, `related_test.dart` |
| G2 (lead) | `demo_mode.dart`, `CLAUDE.md`, `TASKS.md` | | `test/adaptive/resize_test.dart` |

Package notes:
- **A1:** builds the title-route shell behaviour (guide hidden with drawer, chrome hidden in fullscreen, Esc/theater order) against a fake route named `titleRouteName`; B2 names the real route. Until M2 the guide stays visible on title pages. F5 refreshes the library only if the focused page did not handle it (B2's page does).
- **A2:** compact Home draws its own header (key `home-search` on the icon: `goTab(search)` + `searchFocusProvider.request()`). rail/guide omit header and banner.
- **A3:** `SearchField` (key `search-field`) is used by compact Search and by `TopSearch`; only one is mounted per chrome. Compact results stay `TitleTile` rows (with overflow); wider results use the grid.
- **A6:** `settingsTargetProvider` deep links must work in both the push and two-pane layouts.
- **B1 boot race:** `_boot` re-requests the original playlist after tuning (`player_session.dart:129-139`). `BootQueue` holds the target: before boot completes, `load/playIndex/next/prev` only replace it. This is the one intended session logic change besides the additions in section 5.
- **B1:** `close()` drops the `Video` widget before disposing; autoplay off cancels a running countdown; error card "external" pauses first.
- **B2:** the page implements `PlaybackHost`, provides `PlaybackScope`, captures the container in `initState`, disposes the handle after `close()` completes. `PlayerLauncher.openPlaylist`: if `PlaybackScope.maybeOf(context)` accepts, play there; if another title's page, replace it; else push `TitleScreen` on `Navigator.of(context)` (works without a shell). Sheets and toasts pass the page context.

Rules for every agent prompt:
1. Edit only your row. Read-only: `lib/core/**`, `lib/app.dart`, `lib/main.dart`, `lib/data/**`, `pubspec.yaml`, `platform_api.dart`, the C1/C2 contract files not in your row, `settings_target.dart`, every `*_providers.dart` not in your row, `test/ui/fakes.dart`, `test/ui/tmdb_helpers.dart`, `test/adaptive/harness.dart`. Needed changes go to the lead.
2. Existing exported signatures and widget keys stay unless this plan says otherwise.
3. Layout from `chromeOf` or `LayoutBuilder`; interactions from `isPointer`. Never `dart:io Platform` for UI; native calls in the player go through `PlayerSystemUi`.
4. Tests may change where the UI changes, but every behaviour they asserted stays covered. The report lists each removed or rewritten expectation and what covers it now.
5. Run `dart analyze <your files>` and `flock <scratchpad>/flutter.lock flutter test --no-pub <allowed tests>`. No full suite, `flutter build`, `flutter run`, `pub get` (overrides the agent files). Foreign errors are reported, not fixed. **No commit, no push.**

## 7. Tests and verification

- Only the lead runs the full suite (about 4 minutes on the 4-thread i3), with no agent running; a failing `perf_test.dart` budget is rerun alone before it counts.
- qa-reviewer at G1 and G2 diffs test files against `d3da067` and checks that no asserted behaviour was dropped; a lower test count needs an explanation.
- Size matrix, both shapes, no exceptions: touch 360x640, 360x800, 400x900, 915x412, 800x1280, 1280x800; pointer 360x480, 640x900, 800x400, 940x1050, 1280x720, 1920x1080, 2560x1440; text scale 1.3 and 2.0; one smoke over all 9 palettes.
- Shell (A1): phone landscape has no rail; `tester.binding.handlePopRoute()` pops a content page and then reaches the app at root; a sheet covers the bottom bar; resize keeps tab, scroll and pushed page; toast then root push without duplicate-Hero error; shortcuts inert in text fields.
- Player (B1, fake session and system UI): portrait held only on phones; fullscreen enter, back, exit; hold survives page replacement; dispose releases; lifecycle flush; pause during countdown and before boot.
- Watch (B2, fake player): preview creates no player; scrolling every column in every layout keeps one player `State`; replace awaits the old `close()`; back then immediate play waits too; leaving invalidates after close; External pauses; back in fullscreen stays on the page.

Manual G1:
- Linux (release build, BDIX): browse, narrow Hyprland tile, play at 800x400 and in a narrow tile, mouse back, `WATCHDOG_DEMO` at three sizes.
- Phone (debug APK, installs beside the release app with its own data): back from title, Continue watching and Settings pages by button and gesture; sheets cover the bottom bar and clear the status bar; pull to refresh; rotate on Home (no sidebar); search and TMDB filters; download; update check page; a TalkBack pass over Home. **Never clear the owner's index.**

Manual G2:
- Both: preview then Play, resume, episode switch and quick double switch while loading, autoplay next, track and subtitle load, external player round trip, download, copy link, mark watched, Fix match, progress saved on leaving.
- Phone: fullscreen immersive landscape, all gestures, brightness restored and system volume, home button and screen off then return, rotation and system bars correct after leaving from every path, downloaded file playback.
- Linux: resize and retile during playback, theater, fullscreen, leave while fullscreen, GPU rendering log line present, no crash.

## 8. Cut from this round (suggested order)

1. Miniplayer and browsing while playing (next round, owner; needs an app-lifetime playback controller).
2. Card progress bars and watched ticks, watch-change stream, next-up (repository work).
3. Genre shelves, rating sort, TMDB backdrops on cards, list/grid toggle, anchored filter popovers, recent searches.
4. Compositor fullscreen sync, window geometry persistence, dynamic window title, MPRIS; Android picture-in-picture and background audio.
5. Frame step, subtitle drag-and-drop, hover previews, interface-size setting, download folder picker, bulk download actions.
6. Watch history, favourites, user playlists; web.

Noticed, not part of this work: the "External player: Ask every time" setting is read only by settings UI; `pickResume` can disagree with the Continue watching card.

## 9. Owner decisions (answered)

| Question | Decision |
|---|---|
| Linux only, or both platforms? | **Rework the mobile app too** |
| Title click: page or autoplay? | Open the page and wait for Play |
| Card shape | Tall 2:3 posters (16:9 only for video surfaces) |
| Miniplayer | Next round |
| Phone season selector | Stays as it is today; desktop may open on the resume season |
| Commits | Local commits on `ui-rework`, never pushed: after the temp-folder fix (done) and after M1. Releases and pushes only when the owner asks |

## 10. Risks

| Risk | Mitigation |
|---|---|
| The phone app the owner uses daily is now in scope | Trial with the debug APK beside the release app; nothing released without a request |
| Android back with a nested navigator (including gesture back) exits the app or skips a level | `NavigatorPopHandler`, `PopScope` order, pop-route tests, manual phone check |
| Orientation or system bars left locked or immersive after leaving or replacing the player; widget tests cannot see the real system | One exit method, counted portrait hold, fake `PlayerSystemUi` tests, path-by-path phone check |
| Video texture misbehaves when the player moves between layouts; no widget test mounts the real player | Same-route GlobalKey (as today's pinned/fullscreen), no cross-navigator moves; manual gate on both |
| Overlapping or leaked players (weak phones have few hardware decoders) | One owning `State`, `load()` for in-page switches, awaited close, disposal chain |
| Many existing tests are tied to layout; coverage can erode while updating | View sizes fixed first on the old UI, keys kept, per-removal report, QA diff against `d3da067` |
| Shared tree: one slot's half-written file breaks the other's compile | Frozen hubs, restricted test sets in two-writer waves, app-level runs by the lead |
| Serial waves 3 to 5 are slow on this machine | Accepted; safe order without worktrees |
| M1 looks mixed: title and player screens are still old | Stated up front; M2 closes it |
| Larger posters strain the 1,500-file cache and phone memory | Decode at width x DPR in 120 px steps; w342 only for large cards |
| Index revisions reset scroll | `PagedTitleGrid.refreshToken` refreshes in place |
| Box shape's monospace font truncates guide and chip labels | Ellipsis, tooltips, both shapes in the matrix |
| Shortcuts steal typing or button activation | Text-focus guard and player-key focus rule, tested |
| Hyprland may ignore the minimum size or toggle fullscreen itself; GTK mouse back is unverified | Layouts survive 360x400; F/Esc, Alt+Left and the arrow always work |

## 11. Carry-over notes from finished packages

- **For A2:** the shortcut help already lists section 4's grid keys (Enter, Shift+Enter, arrows): implement them. Home still repeats the index banner and BDIX pill at rail/guide. `index_ui_test`'s wide case is likely to fail once the wide banner goes.
- **For A3:** Esc never reaches the shell from a text field, so the search box closes, clears and unfocuses itself; unmodified keys stay in fields; each box does `ref.listen(searchFocusProvider)`. The help lists section 4's search-box keys: implement them. Suggestions (A4): do not debounce again; watch only while the list is open; each text is a new family key, so keep the previous list while loading and read `.value`; under 2 normalised characters the result is empty and Enter still searches; titles equal the Search screen's first 8, so `searchFilterProvider` applies (show that filters are active), people ignore it and may arrive later; picking a person does what `_pickPerson` does.
- **For A6:** a `PopScope` inside a tab stays active while the tab is hidden: gate it on `navIndexProvider`. Esc, Alt+Left and mouse back act only when the content navigator `canPop()`. Three wide cases in `settings_home_test` are expected to fail against the A1 shell until updated. The update check and download run on the Updates page's `context` and `ref`: switching between push and two-pane layouts (rotation, tiling) must keep that page's `State`, or a finished download offers nothing.
- **For A2, A3, A6:** never switch a list's `padding` between null and non-null across layouts: the sliver tree changes shape, rows remount and an open dialog is dropped (found by A5). `PageScaffold` now takes `maxWidth` so the heading centres with a capped body.
- **For G1 (from A5):** `my_application.cc` is not compiled yet; "Show in folder" was never run against a real file manager; check the overflow button against the name column on a 400 px phone (finished row 242 to 194 px, long-press already offers the same) and the download columns at text scale 2.0 on an 800 px window.
- **For B2:** name the route `titleRouteName`; keep focus inside the page so its F5/Ctrl+R wins. `ShellNav.back/goTab` leave fullscreen through `shellExitFullscreenProvider` (media_kit default, bypasses `PlayerSystemUi`): override or listen.
- **For M2:** update the player key rows in `shell/shortcut_help.dart`.
- **For B2 (from A3):** to open Search with text, set `searchQueryProvider` (applied after 250 ms) or call `submitSearch` (`search/ui/search_field.dart`). Search has no "Settings > TMDB" hint; the only one is `tmdb-hint` on the title page.
- **Done in G1:** system back with the suggestion list open over a pushed page closes only the list (`ShellNav.chromeBack`).
- **For G2:** the app ships 23 palettes (`allPalettes`), not the 9 `CLAUDE.md` says. Left as they are: the licence list keeps its own back arrow beside the shell's on wide windows; `PagedTitleGrid` keeps every title scrolled past in memory (not measured at 40k on a weak phone); suggestion list and GTK Enter / input-method composing are untested on real devices.
- **For G1:** `demo_mode` pushes on `ShellNav.content`; pages with an `AppBar` show two back arrows until their package moves them to `PageScaffold`; suggestion lookup measured p95 85 ms at 40k titles / 100k people on the build PC, phone unmeasured.
- **From the G1 review (fixed; tests in `back_gesture_test`, `home_test`, `test/update`):** pages inside the shell must never use Android's predictive back transition: a page that is current on a nested navigator claims the swipe even under a root route (`_withoutPredictiveBack` in `shell_frame.dart`). B2 and M2 keep that for any page or navigator they add inside the shell, and new posters decode through `posterDecodeWidth`. A card action that had to fetch is dropped if the user has moved on or asked for something else. Still open: the real swipe on an Android 16 phone.
- **For G2 (test stability):** the suggestions timing test (`suggestions_test`, p95 < 100 ms over 18 queries, so effectively the slowest one) failed once in a full run at 104 ms and passed alone at 74 ms. Like `perf_test`, it is load-sensitive; CI runners may trip it.
- **Docs (2026-12-06):** `CLAUDE.md` (status bullet, 23 themes, architecture tree, adaptive-UI decision) and `TASKS.md` (Phase 7) updated by the lead; the palette count was verified (20 generated + 3 hand-written).
- **Carry-over from M2 (for the device pass and the next round):** (1) nothing was run on a phone or a Linux window: the `InlinePlayer` moves between the pinned slot, the wide column, theater and fullscreen under one GlobalKey, and only a real run shows whether the media_kit texture survives each move; (2) fullscreen, orientation and system bars go only through `PlayerSystemUi`, so a device bug there has one place to fix; (3) the page closes the player and waits for teardown before it leaves (`replaceWith` awaits `handle.close()`; `dispose` tracks the close in `playerDisposalProvider`), so a slow libmpv close delays the next player, not the back gesture; (4) a `test/adaptive/resize_test.dart` (window resized while playing, every layout in turn) was not written; (5) the miniplayer is the next round and would need the handle to outlive the page.
- **G2 review of M2 (2026-12-06, verdict FAIL, fixed):** MAJOR: two players could overlap, because a page that is popped is disposed only after its transition, so a player started meanwhile (back, then a tap on a card underneath; a tab click, then a card) found nothing to wait for. Fixed twice over: `TitleScreen` closes its player the moment the pop is committed (`PopScope.onPopInvokedWithResult` with `didPop`), and `InlinePlayer._boot` waits for `PlayerDisposals` as its last step before the factory call (loop until not busy). Tests: `test/adaptive/overlap_test.dart` on the new `real_player_rig.dart` (real `InlinePlayer`, fake session); they fail without the fix. Also fixed: the shortcut help now lists the real player keys; the page's key `Focus` is no longer a Tab stop (`skipTraversal`).
- **G2 review, left as they are (decide after the device pass):** (a) the portrait hold lapses for a moment when a related card replaces the page, because `replaceWith` closes the old player (and its hold) before the new page exists; fixing it needs a page-level hold across the swap; (b) the error card's Close on a phone leaves the whole title page, since the handle has no "stop but stay" (`close()` is final); (c) "More like this" can change once after it is shown, when the TMDB match arrives after the page opened; (d) on a 400 px phone the action chip row scrolls without a fade cue ("Fix match" is off screen); (e) dotted file names wrap mid-token in the narrow side column; (f) the phone landscape slot leaves ~165 px for the page (by design). Not provable without a device: status-bar icon contrast on light themes over the black player strip (no `SystemUiOverlayStyle` anywhere in `lib`), the real libmpv dispose time, rapid F/T repeats on the real slot move.

### Owner feedback round 1 (2026-12-06, after the test builds)
- **Themes:** only `claudeLight` and `claudeDark` remain (`ThemeChoice` System/Light/Dark, default System). One pill shape, Inter only. Removed: 21 other palettes, Follow Omarchy, Box shape, JetBrains Mono. Legacy `theme.json` is mapped (followSystem/followOmarchy/no palette to System; the five old light ids to Light; the rest to Dark). Settings > Appearance shows one THEME block with three pill chips. `WATCHDOG_THEME=light|dark|system` in the demo; `WATCHDOG_SHAPE` is gone. Accent text clears 4.5:1 on the page background only (3:1 on card and highlight).
- **Keyboard (phone Search lag):** the shell `Scaffold` has `resizeToAvoidBottomInset: false`; `_KeyboardFree` shows every tab the window with the keyboard away (bottom insets zero, bottom padding pinned to the last no-keyboard value); the wide Settings tab keeps real insets (inline TMDB key field); pushed pages keep real insets so their own `PageScaffold` lifts text fields; `TopSearch`, the category sheet and the suggestion list read insets in leaf widgets (`_AboveKeyboard`). Root causes were per-frame resizes of the whole content navigator and `IndexedStack` (hidden tabs included), `LayoutBuilder` in `PagedTitleGrid`, `MediaQuery.removePadding(context)`, `OverlayPortal`/`didChangeMetrics` in `TopSearch`, and the category sheet rebuilding its child every inset change. Rules for new code: never read `MediaQuery.of` in a tab or a sheet body; read `viewInsetsOf` in a leaf. Known gaps: with the keyboard up the last Search rows sit under it until it closes (needs a footer sliver in `PagedTitleGrid`); the Fix match sheet (`tmdb_match_sheet.dart`) still reads `MediaQuery.of` per frame. Only the phone can show how it feels.
- **Video (PC stutter):** mpv's render call blocks up to `video-timing-offset` (50 ms by default) on Flutter's raster thread. `applyStreamTuning` now sets it to 0 on non-Android. Measured with a render-time counter in a diagnostic build (not kept): 1080p HEVC, i3-4130, render call 26-31 ms -> 2 ms; a native `BLOCK_FOR_TARGET_TIME=0` gave the same. Note for measuring: a Dart frame counter reads 0 for a video-only page (texture updates are not Dart frames); use `WATCHDOG_SELFTEST_FRAMES`-style forced frames or the render timing instead. Real-file playback was not measured (BDIX unreachable from the PC at the time).

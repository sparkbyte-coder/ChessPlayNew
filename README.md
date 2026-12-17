# ChessPlay

<img src="docs/icon.png" width="128" alt="ChessPlay icon">

A native macOS app for playing against **Stockfish** on your own Mac, with an engine **game review** and **AI explanations from a local LLM** (LM Studio, Ollama or llama.cpp) at your level, from Beginner to Super GM. Nothing leaves your Mac.

Free and open source under the [GPL-3.0](LICENSE). Everything bundled is open: Stockfish (GPL-3.0), the standard Cburnett pieces from Wikimedia Commons, and an opening book built from lichess's public-domain opening list. See [Credits](#credits).

---

## Features

### Playing
- The app opens on **Home**, a full-window screen with every choice for a new game: where to start, your side, Stockfish's strength and thinking time, and options. A bar at the bottom sums up the game you have set up; press **Start Game** (Return) to play.
- **Home** button (⇧⌘H) on the game screen goes back to Home. The game in progress is kept: **Resume Game** (Esc) returns to it, and starting a new game replaces it.
- **Start from Standard**: play **White**, **Black** or **Random**.
- **Start from Endgame**: practise the basic mates, each from a **new random position every game**: Queen mate, Rook mate, Two rooks, Two bishops, and Bishop + knight (hard). You have the pieces and the first move; Stockfish defends the lone king. Positions are always fair: legal, the lone king off the edge and not in check, the kings at least three squares apart, no piece next to the lone king, bishops on opposite colours, and never mate in one.
  - **Retry** (⌘R) plays the same position again; **New position** (⇧⌘R) sets up another. Both are next to Home on the game screen.
- **Start from Position** (FEN or PGN): choose **White** or **Black**. The side to move is picked for you and marked *to move*; pick the other side to let Stockfish move first.
  - A **finished game** (a PGN whose Result tag says 1-0, 0-1 or ½-½, e.g. from chess.com or lichess) asks **Review as**: White or Black, with the players' names and ratings. The board opens from that side and the review starts from it. The result is taken from the PGN, with the reason from its Termination tag ("White won on time", "Draw by agreement"). ChessPlay remembers the name you pick, so your next game is opened from your side automatically.
  - The button reads **Go to Board** instead of Start Game.
- **Strength**: Stockfish Skill Level 0–20, shown in plain words (Beginner, Casual, Club, Strong, Expert, Master, Maximum). There is no Elo slider (see *Engine strength* below for why).
- **Thinking time is a maximum per move**: 1 s, 2 s, 5 s, 10 s, 30 s, or **Unlimited**.
  - Stockfish decides how long to think, as it would in a real game: quick on easy moves, the full time on critical ones. It never goes over the limit.
  - When only one legal move exists, it is played immediately.
  - **Unlimited**: Stockfish thinks until you press **Move now**.
- **Opening book** (on by default; switch on Home): Stockfish plays the first moves from an opening book of named lines and varies its openings from game to game (see *Opening book* below).
- **Move now** (⌘. or the ⚡ button) makes the engine play its best move immediately.
- Click-to-move or drag-and-drop, with legal-move dots and capture rings.
- A promotion picker for choosing the piece.
- **Resign** and **flip board** (⌘F).
- Detects checkmate, stalemate, threefold repetition, the 50-move rule, and insufficient material.
- **Allow take-backs** (switch on Home, off by default). When it's off, moves are final, as in a real game. When it's on, go back to any earlier position where it's your move and play a different move. Every later move is dropped and Stockfish replies from there. This works even while Stockfish is thinking, or after the game has ended (resigned or mated).

### Browsing the game
- **Click any move** in the move list to see the position after it.
- **← / →** step back and forward one move. **↑** jumps to the start, **↓** to the latest move.
- **|< < > >|** buttons in the control bar do the same.
- Normally you can only move on the live (latest) position. With **Allow take-backs**, you can also move on an earlier position where it's your turn; positions where it's Stockfish's turn stay view-only. When Stockfish moves, the board jumps back to the live position.
- The line under the move list shows **only the game result**, e.g. "White won by resignation", "Black won by checkmate" or "Draw by threefold repetition". It stays empty during play, apart from a small spinner while Stockfish thinks and an error if the engine can't start.

### Game review (Stockfish)
- When a game is over, or a game was loaded from FEN / PGN, the move list box has a **Review** tab (or press **Review** under the move list). It opens on a setup card: choose the side to review and **your level**, then press **Start Review** (Return).
- Stockfish checks **every position once**, to **depth 25** with 2 lines, stopping at **4 s** per position if depth 25 isn't reached by then. Positions in the opening book get only 0.3 s. A 33-move game takes at most about 4½ minutes. The progress card shows the move and the time left, with **Stop**.
- Every move gets a **class**, in the style of chess.com's Game Review, from how much it lowers the mover's **winning chance**. The winning chance uses Lichess's formula with a steeper curve (k = 0.0055 instead of 0.00368), calibrated on a real game so accuracy and classes land close to chess.com's (88.6 / 79.7 against chess.com's 88.5 / 79.5):

  | Badge | Class | Rule |
  |---|---|---|
  | !! | Brilliant | Gives up material (net, after Stockfish's best reply) and keeps a good position; not when already completely winning, unless it forces mate |
  | ! | Great | The best move, and the only good one (the second-best loses 15 % or more); not a plain recapture, and not when already winning (90 %+) |
  | ★ | Best | Stockfish's first choice |
  | 👍 | Excellent | Loses under 2 % |
  | ✓ | Good | Loses 2–5 % |
  | 📖 | Book | In the opening book |
  | ?! | Inaccuracy | Loses 5–10 % |
  | ? | Mistake | Loses 10–20 % |
  | ✕ | Miss | Lets a forced mate go, or fails to punish the opponent's blunder (an error right after it, from 60 %+), without ending up worse than 45 % |
  | ?? | Blunder | Loses 20 % or more |

- **Results**: both players' **accuracy** (Lichess's game accuracy: the average of the arithmetic and harmonic means of the move accuracies, so big errors weigh more. In the harmonic mean each move counts as at least 10, so a single move at 0, such as a won game thrown away into mate, can't sink the whole game; your side is outlined), a **Move quality** table like chess.com's (Great, Best, Excellent, Mistake, Miss, Blunder, plus Brilliant when there is one; the chevron shows Good, Book and Inaccuracy; click a count to step through those moves), and a **card for the move on the board**: its class, the eval, and Stockfish's best move when it wasn't played. **Forced** moves (the only legal move, or any move once the opponent has a forced mate) aren't labelled, counted in the table, or counted in accuracy; their card says why ("Forced: Black has mate in 3"), and the AI is told the mate can't be stopped. Only notable moves are labelled one by one (Brilliant, Great, Best and the errors): Excellent, Good and Book moves are counted but get no badge, so the labels keep their meaning. The badge sits on the move's square on the board, and the marks appear in the move list (e.g. ♘f6**?**, ♕b8+**!!**).
- Reviews are saved (`~/Library/Application Support/ChessPlay/Reviews/`), so reopening the same game shows its review without running Stockfish again. **Analyse again** checks it again.

### Move-by-move review (local AI)
- Below the Stockfish results, **Explain with AI** has the local AI (set up in Settings, ⌘,) go through **every move of both sides**, told from your side and at your level: your opponent's moves are where the threats come from. Nothing leaves the Mac.
- **Stockfish decides; the AI only explains.** Each part of the game goes to the AI as a fact card in plain words (what each move does, the likely next moves, and for errors Stockfish's full better line and what the move allowed, each with what it leads to: material won, a trade, or a mate), so a small model doesn't have to work out the chess.
- **Errors in depth**: after each part, every error of yours (and your opponent's mistakes and blunders) gets its own request: what went wrong, the plan behind the better move, and one line to try on the board. About 15–20 s per error.
- **Turning points** (moves that lose 10 % or more of the winning chance, by either side) get the most care: why the evaluation swung, the idea the mover missed, and from *what happened next* whether the other side took the chance or missed it too. They always get a board, and each part's overview says where the game swung. If the AI names a move that isn't in Stockfish's facts, it's marked **⚠ Unverified**.
- Text streams in as it's written. **Stop** keeps the finished parts; **Continue** writes the rest; **Rewrite** starts again. **Copy** / **Save…** export the review as Markdown.
- The text is saved per game, side and level. Re-running the Stockfish review deletes it.
- The comments appear in the **move card**, under Stockfish's facts for that move. While the AI writes, the board steps to the move it is writing about, so you watch the comment stream in on the right move. Afterwards, step through the game (arrows, move list or a count in the table) to read each comment.
- **Boards in the commentary.** The AI answers in JSON, kept to a schema by the server (structured output, supported by LM Studio, Ollama and llama.cpp; a server without it gets the same request without the schema). For each move it writes the comment and may pick a board: `better` (the position before the move with Stockfish's better line), `reply` (after the move, with Stockfish's line from there: what an error allows, or what comes next), or `position`, with up to 3 arrows and 4 marked squares. The AI never writes moves for the board: lines are always Stockfish's, and the app drops arrows that aren't moves of the line or real attacks, and squares that don't exist. The board appears in the move card; click the moves under it (or ‹ ›) to step through the line, and the expand button opens it on the main board (‹ › and the arrow keys step, **Back to game** or Esc returns).
- **Opening name**: the app names the opening from the lichess opening list (3,800+ named lines, CC0; `Resources/openings.tsv`, made by MakeBook), shown above the move table. The AI is told the name and explains the opening's idea in the first overview; only for positions not in the list does it name the opening itself.
- The game is split into parts: the opening theory (book moves), then about 4–8 moves each. Each part has a short overview, shown on its first move, then a comment per move.
- **More help for lower levels:**

  | Level | Moves per part | Per move |
  |---|---|---|
  | Beginner | 4 | 2–3 simple sentences: what it does, the basic idea (bring pieces out, the center, king safety, threats), what to notice. Chess words are explained. |
  | Intermediate | 5 | 2 sentences: the plan, the tactic or idea named, what each side threatens. |
  | Advanced | 6 | 1–2 concrete sentences: plans, key squares, why errors were errors. |
  | Super GM | 8 | Terse. Routine moves get "—"; the words go to errors and critical moments. |

- **Facts per move**, worked out by the app so the AI doesn't have to:
  - what the move does and attacks;
  - its idea: develops a piece, takes space in the center, castles, brings the queen out early, moves a piece twice in the opening, takes back, a trade, gets out of check (and how), gives check;
  - pieces it leaves unprotected, and an **offer or sacrifice** (the piece can be taken; when Stockfish rates the move well, the card says the offer is deliberate and works);
  - Stockfish's verdict and the better move;
  - when someone gets a forced mate;
  - and, whenever the position changes for you, a line like "now you are clearly worse", so the AI never guesses who is better.
- The comments stream in part by part. Stop keeps the finished parts, and **Finish the review** writes the rest. It's saved per game, side and level, and **Copy** / **Save…** include it in the Markdown.
- Speed: Gemma 4 12B wrote the Beginner review of a 17-move game (5 parts) in about 2¼ minutes. A 33-move game takes about 4–5 minutes.
- Design: [docs/ai-analysis-design.md](docs/ai-analysis-design.md).

### Local AI settings (⌘,)
- **ChessPlay → Settings… (⌘,) → AI** sets up the local AI that will explain reviews. It runs on this Mac (LM Studio, Ollama or llama.cpp); nothing leaves the Mac.
- **Server**: found automatically on first open (LM Studio 1234, Ollama 11434, llama.cpp 8080), or type an address. **Detect** looks again.
- **Model**: the server's chat models (embedding models hidden). With LM Studio it shows **Ready**, **Not loaded** or a warning when the model was loaded with too little context (reviews need 8K tokens). **Load** / **Reload** loads it with 16K context (it unloads an old copy first).
- **No thinking mode**: thinking models like Gemma 4 are always asked to answer directly (`reasoning_effort: "none"`). Stockfish has already found the moves and the AI only explains the facts it is given; thinking would use up the answer length and turn a 2 s answer into about a minute.
- **Test connection** streams a one-sentence answer and shows how long it took (Gemma 4 12B, 4-bit MLX, on an M4: about 2–3 s).

### FEN / PGN
- **Copy FEN** (⇧⌘C): copies the position currently on the board, including a browsed position.
- **Copy PGN** (⌥⌘C): copies the whole game with headers. If the game started from a FEN, the PGN includes the `SetUp`/`FEN` tags.
- **Play from a position**: on Home, choose *Start from: Position* (or File → *New Game from Position…*, ⇧⌘N). Paste a FEN, a full PGN, or just moves like `1. e4 e5 2. Nf3`.
  - The parser handles comments `{…}`, variations `(…)`, NAGs `$1`, `!?` marks, `0-0`, and moves with or without move numbers.
  - Home tells you what it read ("Game loaded after 5... Nf6 · White to move") or why it can't be used (e.g. missing king, illegal move "Ke3" at move 1).
  - A loaded PGN keeps its moves, so you can browse them.
- *New Game from Position* (⇧⌘N) fills in the clipboard for you if it holds a FEN or PGN.
- The copy menu is also in the control bar (📄 icon).

### Look and feel
- **Light and dark mode.** ChessPlay follows the macOS setting by default; **Settings ▸ General** (⌘,) can keep it Light or Dark. Dark mode uses a soft charcoal (`#2E3035` / `#34363B` / `#3C3F45`) rather than near-black; the board keeps its colours.
- The standard **Cburnett** pieces (the set Wikipedia and lichess use), with a soft drop shadow down-right. **Settings ▸ Pieces** (⌘,) has two sliders that update the board live: **Sharpness** blends from soft ivory `#F3EFE6` / charcoal `#383838` (0) to pure white and black (100), default 40; **Shadow** sets the shadow strength, default 43.
- A soft grey-blue board (light `#E8E4DD`, dark `#949EA9`), rounded, with a wide soft shadow, and coordinates outside the board (`A–H`, `1–8`).
- **Last move marking** (Game ▸ Last Move):
  - **Highlight Squares** (default): the from and to squares get `#FFFF33` at 50% opacity, shown instantly. A click-selected square uses the same yellow; nothing is highlighted while you drag.
  - **Arrow**: a gold gradient arrow, L-shaped for knight moves, with a rounded tail and a soft shadow. It fades in after the move.
  - **Both** shows the highlight and the arrow together.
- **Legal-move hints**: dots (about a third of the square) and capture rings in black at 14%. They pop in with a springy overshoot (`cubic-bezier(.34, 1.56, .64, 1)`, 0.15 s) and shrink away when they disappear.
- The move list and engine lines use **figurine notation**: piece letters (K Q R B N) are shown as small Cburnett pieces, as in chess books. **Game → Piece Symbols in Moves** switches back to plain letters (`Nf3`, `O-O`, `exd5`).
- **Sharp at any size**: the pieces are SVGs, rendered once to the exact pixel size on screen (square size × display scale) and shown 1:1. The board size snaps to whole points so squares stay on the pixel grid. Rendered pieces are cached for the last few sizes, so resizing stays smooth. If the piece files are missing, Unicode chess glyphs are used instead.

---

## Engine

- **Stockfish 19**, bundled inside the app (`Contents/Resources/Engines/stockfish`). It was copied from Homebrew into `Resources/Engines/`; the neural network is built into the single 100 MB file, which needs only macOS's own libraries. It runs as a child process and talks the UCI protocol.
- If the bundled copy is missing, the app falls back to Homebrew's `/opt/homebrew/bin/stockfish`.
- The binary is **not kept in git** (too big). `scripts/copy_stockfish.sh` copies it again from Homebrew. Stockfish is GPLv3; its licence is kept next to it as `Stockfish-Copying.txt`.
- Settings: `Threads` = half the CPU cores, `Hash` = 256 MB, `UCI_LimitStrength false`, `Skill Level` from Home.

### Engine strength (why there's no Elo slider)
Early versions had an Elo slider using Stockfish's `UCI_Elo`. A "1800" engine turned out to be easy to beat. From Stockfish 19's source (`search.h`, `Skill`):
- `UCI_Elo 1800` maps to skill level ≈ 3.35.
- At that level Stockfish picks its move from a **depth-4 search**: it looks at its top 4 candidate moves (MultiPV 4) and adds deliberate randomness.
- So thinking time has no effect on its strength.
- The scale is calibrated against other engines, not against humans.
- Measured over 3 self-play games checked by full-strength Stockfish: **1–3 blunders and 6–11 mistakes per game**.

So ChessPlay uses Stockfish's **Skill Level** (0–20) instead, labelled in plain words rather than engine Elo numbers, which mean little to human players.

### "Up to N seconds" time management
GUIs like Fritz give the engine a **clock** rather than a fixed time, and let its own time management decide.
- For a limit `N`, ChessPlay sends Stockfish a private clock: `go wtime 2N btime 2N winc N/5 binc N/5`.
- ChessPlay also sends `stop` at exactly `N` as a hard cap.
- Calibrated on Stockfish 19 test positions: quiet positions use ~25–40% of N, while sharp or complex ones would want ≥100% and are capped at N.
- Example self-test with N = 3 s: 1.04, 0.66, 0.60, **3.03 (capped)**, 1.02, 0.60, **3.04 (capped)**, 1.80 s.
- **Unlimited** uses `go infinite`, and Move now sends `stop`.

### Opening book
- **Book:** `Resources/book.bin`, built by `swift run MakeBook` from lichess's [chess-openings](https://github.com/lichess-org/chess-openings) list (CC0, public domain), kept in `data/openings/`. Each of its 3,865 named opening lines adds 1 to the weight of every move on it, so the moves that many named lines go through (the main lines) weigh the most. The result is 8,192 entries (128 KB).
- **Key table:** `Resources/polyglot-random64.txt` holds the standard 781 Polyglot Random64 numbers, taken from python-chess's `polyglot.py`. A test checks the position keys against the official examples in the [format spec](http://hgm.nubati.net/book_format.html).
- **Reader:** `ChessCore/PolyglotBook.swift`. It computes the position key and binary-searches the 16-byte entries. It converts castling from Polyglot's "king takes rook" form (e1h1 → e1g1), checks every move is legal, and skips weight-0 ("never play") moves.
- **Which move is played:** at each book position, the engine first drops **rare moves**: any move with under 5% of that position's book games (the most popular move is always kept). It then takes the **10 most popular** of what's left and plays the **one it played longest ago**. Moves it has never played come first, most popular first. So the first game uses the main line, the next time that position comes up it plays the second move, and so on through the top 10 before cycling. The history is kept per position across games (UserDefaults key `bookHistory`), handled by `Engine/OpeningBook.swift`.
- **Leaving the book:** once a position has no book move, the book isn't consulted again that game and Stockfish thinks normally. Book moves are played after about 0.4 s.
- **Why the 5% cutoff:** without it, rare sidelines get a top-10 slot and come up as often as the main lines.

---

## Project layout

```
ChessPlay/
├── Package.swift                 Swift package (macOS 15+, Swift 6 tools, Swift 5 language mode)
├── scripts/build_app.sh          Builds build/ChessPlay.app (release, ad-hoc signed)
├── scripts/copy_stockfish.sh     Copies Homebrew's Stockfish into Resources/Engines
├── scripts/make_icon.sh          Builds Resources/AppIcon.icns and docs/icon.png (dark or light bishop) via make_icon.swift
├── data/openings/                lichess chess-openings TSVs (CC0), the source of the opening book
├── Sources/
│   ├── ChessCore/                Pure chess logic, no UI
│   │   ├── Position.swift        Board, legal move generation, FEN, SAN, draw rules, perft
│   │   ├── Game.swift            Move history, results, UCI position command, PGN export
│   │   ├── PGN.swift             FEN/PGN import, SAN parsing, position validation
│   │   ├── PolyglotBook.swift    Polyglot book reader + top-10 least-recently-used picker
│   │   ├── Endgames.swift        Basic mates: random fair positions for each endgame
│   │   ├── Review.swift          Game review math: winning chance, verdicts, accuracy, key moments
│   │   └── ReviewPrompts.swift   Fact cards in plain words, move-by-move chapters and move ideas, prompts per level, answer parsing, ⚠ check
│   ├── MakeBook/                 `swift run MakeBook`: builds Resources/book.bin and openings.tsv from data/openings
│   └── ChessPlay/                The app
│       ├── ChessPlayApp.swift    App entry, window, menus and keyboard shortcuts
│       ├── AppResources.swift    Finds files from Resources/ (inside the .app or the source tree)
│       ├── Engine/UCIEngine.swift   Stockfish process, UCI I/O, time management, logging
│       ├── Engine/OpeningBook.swift Loads the book, remembers when each book move was played
│       ├── Game/GameController.swift  Game flow, engine turns, browsing, clipboard, review state
│       ├── Review/GameReviewer.swift  Runs Stockfish over every position of a finished game
│       ├── Review/ReviewStore.swift   Saves reviews as JSON, keyed by a hash of the game
│       ├── AI/LocalLLM.swift          Local AI settings, server detection, model list/load, streaming chat
│       ├── AI/ReviewWriter.swift      Asks the AI moment by moment, streams and saves the notes, Markdown export
│       ├── UI/
│       │   ├── Theme.swift           Board and UI colours
│       │   ├── GameAssets.swift      Loads the Cburnett SVG pieces and renders them pixel-sharp
│       │   ├── BoardView.swift       Board, pieces, arrow, input, promotion picker
│       │   ├── BoardPanel.swift      Coordinates, side-to-move marker, control bar (+ eval bar, hidden)
│       │   ├── SidePanel.swift       Players, Moves / Review tabs, clickable move list, result line
│       │   ├── ReviewTab.swift       Review tab: setup, accuracy, move classes, AI move by move
│       │   ├── SettingsView.swift    Settings window (⌘,): local AI server, model, test
│       │   ├── Figurines.swift       Piece symbols in moves (small Cburnett pieces)
│       │   ├── HomeView.swift        Home screen: new game options, FEN/PGN input
│       │   └── GameSetupParts.swift  Header, side tiles and status pill used by Home
│       └── SelfTest.swift        Headless self-test and reference rendering
├── Resources/                    Copied into the .app: book.bin, polyglot-random64.txt, AppIcon.icns,
│                                 Pieces/cburnett/*.svg, Engines/ (stockfish — not in git — + licence)
├── Tests/ChessCoreTests/         Tests: perft, SAN, draw rules, FEN/PGN loading, book and book data, endgame positions, review math, prompts
└── docs/ai-analysis-design.md    Design for AI explanations of a review (local LLM first)
```

The move generator is verified with **perft** against the standard reference counts:
- start position to depth 4 (197,281)
- Kiwipete to depth 3 (97,862)
- the "position 3", "position 4" and "position 5" test positions

These catch castling, en passant and promotion bugs.

---

## Build and run

Requirements: macOS 15+, Xcode (Swift 6 toolchain). Homebrew Stockfish is only needed once, to copy the engine into the project. The built app is self-contained: engine, pieces and book are all inside it.

```bash
brew install stockfish            # only if Resources/Engines/stockfish is missing
./scripts/copy_stockfish.sh       # ditto
./scripts/build_app.sh
open build/ChessPlay.app
```

Run the tests:

```bash
swift test -c release
```

### App icon
The icon is the Cburnett black bishop on a 2×2 corner of the ChessPlay board, in the macOS rounded-square style. `scripts/make_icon.sh` redraws it; `./scripts/make_icon.sh light` uses the white bishop instead. Rebuild the app afterwards.

### Opening book
`swift run MakeBook` rebuilds `Resources/book.bin` and `Resources/openings.tsv` (opening names by position) from `data/openings/*.tsv`. To update the openings, download the latest `a.tsv`–`e.tsv` from [lichess-org/chess-openings](https://github.com/lichess-org/chess-openings) into `data/openings/` first.

### Debugging helpers
- **Engine log**: start the app with `CHESSPLAY_ENGINE_LOG=/path/to/file` to record every UCI line sent and received, with timestamps.
- **Self-test**: `build/ChessPlay.app/Contents/MacOS/ChessPlay --selftest out.png` does the following:
  1. Loads a Ruy Lopez PGN and plays a few moves against Stockfish (3 s limit).
  2. Checks navigation and the FEN/PGN copy round-trip.
  3. Renders the window to `out.png`, prints the PGN, and quits.
  - `CHESSPLAY_UNLIMITED=1` tests Unlimited mode with automatic Move now.
  - `CHESSPLAY_BROWSE_PNG=path` also renders the board while browsing.
  - `CHESSPLAY_REFERENCE=1` (or `2`) renders 1.e4 e5 at 90 pt squares for a close look at the board and pieces.
  - `CHESSPLAY_SCHEME=dark` renders any of the screens below in dark mode.
  - `CHESSPLAY_REVIEW_DIR=dir` reviews Morphy's Opera Game (quick: 0.4 s per position), prints the verdicts and key moments, and renders the Review tab to `dir`.
    - Add `CHESSPLAY_REVIEW_WALK=beginner` (or another level) for the move-by-move review instead. It prints the parts, the second part's fact card, the time per part and every comment, and renders the Move by move page.
    - Add `CHESSPLAY_REVIEW_WALK_ERROR=n` with `CHESSPLAY_REVIEW_WALK` to write only the in-depth note for the reviewed side's n-th error (quick check of the prompts).
    - Add `CHESSPLAY_REVIEW_WALK_PEEK=1` with `CHESSPLAY_REVIEW_WALK` to stop after a few moves and render the window and the card mid-stream.
    - Add `CHESSPLAY_REVIEW_AI=beginner` (or `intermediate`, `advanced`, `superGM`) to have the local AI explain Black's moments. It prints the first fact card, the summary prompt, the notes with any ⚠ moves, and the Markdown, then renders the tab. The test files it saves are removed afterwards.
  - `CHESSPLAY_AI_DIR=dir` checks the local AI server (detect, models, a test answer), and renders the AI settings to `dir`. Saved settings are left as they were.
  - Note: the self-test uses the system clipboard.

---

## Keyboard shortcuts

| Action | Shortcut |
|---|---|
| Home | ⇧⌘H |
| Resume game (on Home) | Esc |
| Retry endgame position | ⌘R |
| New endgame position | ⇧⌘R |
| New game (Home, standard start) | ⌘N |
| New game from position (Home, FEN/PGN) | ⇧⌘N |
| Copy FEN / Copy PGN | ⇧⌘C / ⌥⌘C |
| Previous / next move | ← / → |
| Start / latest move | ↑ / ↓ |
| Flip board | ⌘F |
| Move now | ⌘. |

---

## Ideas for later
- **Game clocks** for both sides (e.g. 15+10), with Stockfish managing its own time as in a real game.
- AI explanations with **OpenAI and Anthropic** (keys in the Keychain), and follow-up questions about a moment.
- Saving games to a PGN file.

---

## Licence

ChessPlay is free software: you can redistribute it and/or modify it under the terms of the **GNU General Public License, version 3 or later**. See [LICENSE](LICENSE).

## Credits

| Part | Author | Licence | Source |
|---|---|---|---|
| **Stockfish 19** chess engine (bundled in the app, not in git) | The Stockfish developers | GPL-3.0 | [stockfishchess.org](https://stockfishchess.org), licence in `Resources/Engines/Stockfish-Copying.txt` |
| **Cburnett** chess pieces (`Resources/Pieces/cburnett/`) | Colin M.L. Burnett (colours softened for ChessPlay) | GPL-2.0-or-later (also offered under BSD-3-Clause, CC BY-SA 3.0 and GFDL) | [Wikimedia Commons: SVG chess pieces](https://commons.wikimedia.org/wiki/Category:SVG_chess_pieces) |
| **Opening names and lines** (`data/openings/`, source of `book.bin`) | lichess.org contributors | CC0 1.0 (public domain) | [lichess-org/chess-openings](https://github.com/lichess-org/chess-openings) |
| **Polyglot Random64 key table** (`Resources/polyglot-random64.txt`) | Fabien Letouzey (Polyglot format); values as published in python-chess | GPL | [Polyglot book format](http://hgm.nubati.net/book_format.html) |

Not affiliated with Stockfish, lichess or Wikimedia.

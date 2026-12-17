# AI game analysis: design (local LLM first)

Status: design, not built yet. OpenAI and Anthropic come later and slot into the same pieces.

## Goal

After a game (or for a loaded PGN), explain what happened, at the player's level:
Beginner, Intermediate, Advanced or Super GM.

**Stockfish decides what happened; the AI only explains it.** The app writes every chess fact
(the move, the verdict, the better move, the evaluation, the line). The AI writes the "why" in
words. Small local models are weak at chess, so they are never asked to judge or calculate.

Non-goals for now: follow-up questions, cloud providers, analysing a game still in progress.

## User flow

1. Game ends (mate, resign, draw), or a PGN is loaded. The side panel's white box gets two tabs:
   **Moves | Review**.
2. Review tab: level picker (remembered), side picker for loaded games (White / Black; for your
   own games it's your side), and **Analyze**.
3. **Step 1, Stockfish** (about 1 min): "Checking move 23 of 61", with Stop. When done, the
   move list shows ?! ? ?? marks, the Review tab shows accuracy and the key moments with the facts.
   This works with no AI at all.
4. **Step 2, AI** (about 1–2 min): under each key moment the explanation streams in, then the
   summary and "What to practise". Stop at any time; finished sections stay.
5. Moves in the text are clickable (jump the board). **Copy** and **Save as Markdown**.
6. If the AI server isn't running, step 1 still works and step 2 says how to start it.

## Pieces

```
ChessCore (pure, unit-tested)
  Game.swift            + tags (White, Black, Result, Event…) kept from PGN
  Review.swift          ReviewFacts, MoveVerdict, win %, accuracy, key-moment picking,
                        SAN extraction for the ⚠ check

ChessPlay app
  Engine/GameReviewer.swift   own Stockfish process; one search per position; progress; cancel
  AI/LocalLLMClient.swift     server discovery, model list, context check, streaming chat
  AI/ReviewPrompts.swift      level profiles, system prompt, fact cards, summary prompt
  AI/ReviewWriter.swift       runs the prompts moment by moment, collects text, ⚠ check
  AI/ReviewStore.swift        saves reviews in Application Support
  UI/ReviewTab.swift          the Review tab
  UI/SettingsView.swift       Settings window (⌘,), AI section
```

## Step 1: Stockfish pass

**One search per position, not two per move.** Positions 0…N (N = number of half-moves).
The search of position *i* gives both "eval before move *i*" and, from the mover's opponent's
view, "eval after move *i − 1*". So a 60-move game is 121 searches.

- Separate `UCIEngine`, like the Analyzer, so play and hints are untouched.
- `setoption MultiPV 2`, `Threads` = all cores but one (the game is over), `Hash 512`.
- `go depth 25 movetime 4000` per position, MultiPV 2: depth 25, capped at 4 s, so a 33-move game is done in under 5 minutes. Book positions get `movetime 300`. The self-test uses 0.4 s per position.
  Keep the last complete `info` set per `multipv` (ignore `lowerbound` / `upperbound`).
- Skip the search for terminal positions (mate, stalemate): their value is known.
- Book moves: still searched (we need the evals), but marked **book** via the Polyglot book.
- Scores converted to White's view and stored as cp or mate.

Per position we store:

```swift
struct PositionEval {          // position before move `ply`
    let ply: Int
    let fen: String
    let lines: [EngineLine]    // up to 3: score (White's view), SAN line (≤ 8 plies)
}
struct EngineLine { let cp: Int?; let mate: Int?; let sans: [String] }
```

### Verdicts (Lichess method)

Win chance from a score: `win% = 50 + 50 · (2 / (1 + e^(−0.00368208 · cp)) − 1)`
(mate for the mover = 100, mated = 0). For each move, from the mover's view:

`drop = win%(before, best) − win%(after, played)` (in percentage points)

| Verdict | Mark | Drop |
|---|---|---|
| Blunder | ?? | ≥ 15 |
| Mistake | ? | ≥ 10 |
| Inaccuracy | ?! | ≥ 5 |
| Good / best | – | < 5 |

These are Lichess's thresholds (0.3 / 0.2 / 0.1 on its −1…1 "winning chances" scale, which is
15 / 10 / 5 points of win %). Extra flags:
- **Missed mate**: there was a forced mate before and the played move loses it.
- **Only move**: the played move was best and the second-best line is ≥ 15 points worse.
- **Book**: the move is in the opening book.

Move accuracy (Lichess): `103.1668 · e^(−0.04354 · drop) − 3.1669`, clamped 0…100.
Game accuracy per side: mean of move accuracies (Lichess also weights by volatility; the plain
mean is close enough to start).

```swift
struct MoveReview {
    let ply: Int, san: String, side: Side
    let verdict: MoveVerdict          // best, good, inaccuracy, mistake, blunder
    let flags: Set<MoveFlag>          // book, onlyMove, missedMate
    let winBefore: Double, winAfter: Double   // mover's view
    let best: EngineLine              // what Stockfish wanted
}
struct ReviewFacts {
    let moves: [MoveReview]
    let accuracy: [Side: Double]
    let keyMoments: [Int]             // plies, picked per level (below)
}
```

### Key moments

From the reviewed side's moves, rank by `drop` (biggest first); also include a move where the
opponent blundered and the reviewed side failed to punish it (that shows up as the side's own
drop on the next move). Take the top *k* for the level, then show them in game order.

| Level | k | Minimum verdict |
|---|---|---|
| Beginner | 3 | mistake |
| Intermediate | 5 | mistake |
| Advanced | 8 | inaccuracy |
| Super GM | all | inaccuracy |

If fewer moments qualify, show fewer ("A clean game: only 2 real mistakes").

## Step 2: local AI

### Server and model

- **Discovery**, in order: the saved URL, then `localhost:1234` (LM Studio), `11434` (Ollama),
  `8080` (llama.cpp). A server counts if `GET /v1/models` answers.
- **Models**: LM Studio's native `GET /api/v1/models` when available (gives `type`, so embedding
  models are hidden, plus the loaded context); otherwise `GET /v1/models`.
- **Context check** (LM Studio): `loaded_instances[].config.context_length` of the chosen model.
  The prompts are small (fact card ≤ ~1.5K tokens, summary ≤ ~2.5K, answer ≤ ~600), so **8K is
  enough**; under 8K the Settings window warns and offers **Load with 16K context**
  (`POST /api/v1/models/load {"model": key, "context_length": 16384}`).
  Other servers: shown as unknown, with a note on how to raise it.
- Settings (UserDefaults): `ai.serverURL`, `ai.model`, `ai.thinking` (off by default). The level is picked in the Review tab (`reviewLevel`, Beginner by default). No secrets yet.
- Thinking is switched off with `"reasoning_effort": "none"` (LM Studio honours it for Gemma 4; measured on the M4: 2 s answer instead of ~64 s). If a server rejects the option with 400, the request is sent again without it.
  **Test connection** sends "Reply with one short sentence" and shows the time taken.

### Request

OpenAI-compatible `POST /v1/chat/completions`, which LM Studio, Ollama and llama.cpp all serve:

```json
{ "model": "<chosen>", "stream": true, "max_tokens": 600,
  "messages": [ {"role": "system", "content": "<level system prompt>"},
                {"role": "user",   "content": "<fact card>"} ] }
```

- No sampling parameters: the server's per-model defaults apply (Gemma's recommended
  temperature 1, top-k 64, top-p 0.95 come from LM Studio's preset).
- Stream parsing: Server-Sent Events, `data: {…}` lines, text in `choices[0].delta.content`,
  end at `data: [DONE]`. Thinking text (`delta.reasoning_content`, or `<think>…</think>` inside
  the content) is hidden; the UI shows "Thinking…" meanwhile.
- One request at a time. Timeout per request: 3 minutes (first token can be slow while the
  model loads). Errors in plain words: server not running / model not loaded / context too small.

### Prompts

**System prompt** (one per level) — the shared rules:

> You explain chess games to a player. The facts come from Stockfish and are correct.
> Never invent moves or variations: only mention moves that appear in the facts.
> Don't calculate. Don't repeat the evaluation numbers unless told to.
> Write in plain text, no headings, no lists. Keep to the length asked.

plus the level part:

| Level | Voice and limits |
|---|---|
| Beginner | Simple words, no jargon, no numbers, at most one move mentioned besides the played one, 2–3 sentences, end with what to check next time (e.g. "is my piece protected?"). Encouraging. |
| Intermediate | Name the tactic or idea (fork, pin, weak king), short lines are fine, 3–4 sentences. |
| Advanced | Positional and concrete: plans, weak squares, the line and why it works, evals allowed, 4–6 sentences. |
| Super GM | Dense, technical, alternatives and move-order points, compact. |

**Fact card** (one per key moment, written by the app):

```
Level: Beginner. You are reviewing Black's play.
Move 14 (Black): 14...Nxe5. Verdict: blunder (winning chance 55% → 12%).
Before the move (FEN): r1bqkb1r/...
Stockfish's best: 14...Bd6, line: 14...Bd6 15.O-O O-O.
What the played move allows: 15.Qa4+ (line: 15.Qa4+ c6 16.Qxe4).
Phase: middlegame. Material before: equal.
Explain why 14...Nxe5 was a mistake and what to look for next time.
```

**Summary prompt** (one, at the end): accuracy per side, the result, the list of key moments
(move, verdict, better move — no FENs), phase notes (book exit move, when it went wrong). Asks
for: a 2–4 sentence summary, then exactly three things to practise, one per line.

### ⚠ check

After each answer, extract SAN-looking tokens (`[KQRBN]?[a-h]?[1-8]?x?[a-h][1-8](=[QRBN])?[+#]?`
and castling). Any that is not in the fact card (played move, best line, punishing line) gets a
small ⚠ with the tooltip "Not from Stockfish — check this".

## Review tab (UI)

```
[ Moves | Review ]
Level: [Beginner ▾]   Side: [Black ▾]   [Analyze]

Accuracy  White 84%  ·  Black 71%           (after step 1)

14...♘xe5 ??  Blunder                         ← app (click = jump)
Better: 14...♗d6
  [AI] Your knight took a pawn but left your king open: White checks
       with ♕a4+ and wins the knight next. Before capturing, ask: "what
       checks does my opponent have?"
…
Summary · What to practise                    ← AI
[Copy] [Save as Markdown]
```

- Move list: verdict marks after each reviewed move, coloured (?! yellow, ? orange, ?? red).
- States: idle → Stockfish running (progress, Stop) → facts → AI writing (per section) → done.
- Moves inside AI text render with figurines and are clickable.

## Saving

`~/Library/Application Support/ChessPlay/Reviews/<hash>.json`, keyed by a hash of the start FEN
plus moves. Holds the facts (step 1) and, per level, the texts and the model used. Reopening a
game shows the saved review instantly; **Re-run** redoes it.

## Game tags

`Game` keeps the PGN tags (White, Black, Result, Event, Date) so a loaded game shows the players
and counts as finished if `Result` is `1-0`, `0-1` or `1/2-1/2`. Copy PGN writes them back.

## Testing

- ChessCore unit tests: win % and accuracy formulas against Lichess's numbers, verdict thresholds,
  mate handling, key-moment picking per level, SAN extraction for ⚠, PGN tags round trip.
- Self-test renders: Review tab in each state with canned facts and canned AI text.
- Live test (only when a local server answers): one fact card end to end, checks text streams
  and the ⚠ check runs; skipped otherwise.

## As built (phase 2)

Changes from the design above, from testing with Gemma 4 12B:
- **Answers in fixed parts.** Free text from a 12B model rambled and repeated itself. Each card
  now ends with "Answer in exactly this format": `WHY:` / `BETTER:` / `TIP:` (TIP for Beginner and
  Intermediate). The summary uses `SUMMARY:` and three `PRACTISE:` lines. `ReviewPrompts.parseNote` /
  `parseSummary` read them; text without labels is shown as is.
- **More facts in words.** Each card says what each move does, what the moved piece attacks
  afterwards (protected or not), which pieces are left unprotected, and Stockfish's lines
  spelled out in words.
- **Material** is compared with the best line ("ends up with less material: worth a pawn"),
  counted only at quiet points, so a half-finished exchange never counts. An earlier version
  counted from mid-exchange and told the model something false.
- **Beginners get no percentages**: the position is described as "a bit worse", "clearly worse",
  and so on. With percentages, the model invented "you kept your advantage".
- **The summary is told the result plainly** ("Black lost the game", how it ended, the turning
  point) and asked to be honest. Before that it called a 17-move loss "a solid game".
- Explanations are saved per game, side and level (`<hash>-ai-<side>-<level>.json`) and deleted
  when the Stockfish review is redone.

## Move-by-move review (added after phase 2)

The key moments explain the errors; the user also wanted the whole game explained move by move,
**with more help for lower levels** (a Super GM needs little; a beginner needs every idea explained).

- **Chapters**: the book moves (if 4+ plies), then chunks of 8 / 10 / 12 / 16 plies
  (Beginner / Intermediate / Advanced / Super GM). A tiny last chunk is folded into the one
  before it. One request per chapter, so the text reads as a story and appears part by part.
- **Chapter card**: one line of facts per move (both sides, "you" / "your opponent"):
  - what the move does and attacks;
  - the app's idea tags: develops, center, castles, queen out early, piece moved twice,
    recapture, trade (protected victim of about equal value), escaping check (king move /
    capture / block), check and mate, and an offer or sacrifice (the moved piece can be taken
    by a cheaper piece or isn't protected; "deliberate and works" if Stockfish rates it best
    or good);
  - unprotected pieces, the verdict, the better move and reply for errors, forced mates;
  - a standing line ("After this move, Black (you) was clearly worse") only when the
    reviewed side's standing changes.
  The card ends with the answer template: `OVERVIEW:` then one `7.Qb3: <comment>` line per move.
- **Parsing** (`parseChapter`): labels are matched by move number and side, so the model's
  SAN spelling doesn't matter. A dash separator needs spaces (because of `O-O-O`). Lines for
  moves outside the chapter are ignored.
- Tested on the Opera Game with Gemma 4 12B: the first version missed the sacrifices
  (16.Qb8+ "attacks a pawn") and invented an advantage. With the sacrifice, check and
  standing facts, it explains 10.Nxb5 and 16.Qb8+ as sacrifices and 11...Nbd7 as blocking the check.
- Saved as `<hash>-ai-walk-<side>-<level>.json`.

## Build phases

1. **Stockfish review** — GameReviewer, ChessCore Review math, PGN tags, Moves | Review tabs,
   verdict marks, accuracy, key moments with facts, saving. *Done when:* a 40-move game reviews
   in about a minute, marks match a Lichess analysis of the same game closely, tests pass.
2. **Local AI** — Settings window, LocalLLMClient, prompts per level, ReviewWriter, ⚠ check,
   Copy / Save as Markdown. *Done when:* with Gemma 4 12B in LM Studio, a game produces
   level-appropriate text for every key moment plus the summary, and Stop works.
3. **Later** — OpenAI and Anthropic (keys in Keychain; a big model can take the whole game in
   one request), follow-up questions.

## Open points

- Review both sides at once for loaded games, or one side at a time (designed as one side)?
- ~~Fixed 0.4 s per position?~~ Decided: depth 25, max 4 s per position (33 moves in < 5 min).
- Should the summary also be shown before the AI step, as a plain app-written line
  ("3 mistakes, 1 blunder; accuracy 71%")? (Designed: yes.)

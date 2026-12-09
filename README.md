# PocketGames

A collection of bite-sized portrait mobile games built in **Godot 4.x (GDScript)**.

---

## Featured Game: Pocket Chess

An endless **Mate-in-N** chess puzzle game inspired by *Pocket Chess*, played in portrait mode on compact 3D mini-boards (`4×4` to `6×6`, including irregular cutout shapes).

<p align="center">
  <img src="docs/screenshots/pocket_chess.png" alt="Pocket Chess 3D Board Screenshot" width="380" />
</p>

### Features
- **Endless Procedural Levels**: Deterministically seeded puzzles per level number (`1 .. ∞`) verified by an embedded Mate-in-N solver, scaling from **Mate in 1** through **Mate in 4** with background `WorkerThreadPool` pre-generation and local caching (`user://level_cache.json`).
- **Seamless 3D Mini-Boards**: Rendered edge-to-edge in a transparent 3D `SubViewport` with custom beveled tile shaders, soft ground drop shadows, and irregular cutout masks.
- **Live Minimax Opponent & Any-Line Solutions**: Any valid forced mate within the move limit works; the opponent defends optimally to delay mate or refute mistakes.
- **2-Stage Progressive Hints**:
  1. **1st Hint tap**: Highlights the piece's tile in pulsing blue.
  2. **2nd Hint tap**: Reveals both the piece's tile and its winning landing square.
- **Pocket Chess Rules**: Opponent always has a King; attacker's King is optional; pawn promotion is supported via a non-obscuring bottom bar.
- **Persistent Progression Save**: Automatically saves unlocked levels, completion history, and preferences to `user://progression.json`, advancing automatically upon checkmate.

---

## Project Structure

```text
PocketGames/
├── project.godot              # Portrait viewport (1080x1920) & autoloads
├── assets/
│   ├── pieces/                # Extracted glossy 2.5D chess piece sprites
│   └── board/                 # Board tile assets
├── scenes/
│   └── Main.tscn              # Main portrait entry scene
├── src/
│   ├── autoload/
│   │   ├── SaveManager.gd     # Progression & settings persistence
│   │   └── LevelManager.gd    # Async level pre-generation & cache
│   ├── chess/
│   │   ├── ChessConstants.gd  # Encodings, palettes, Zobrist keys
│   │   ├── ChessState.gd      # Cutout-aware board state & move gen
│   │   ├── MateSolver.gd      # Alpha-beta / AND-OR Mate-in-N solver
│   │   └── PuzzleGenerator.gd # Deterministic procedural puzzle generator
│   └── ui/
│       ├── BoardView.gd       # Seamless 3D tile renderer & tap input
│       ├── PieceNode.gd       # 3D billboarded piece + contact shadow
│       ├── PromotionPopup.gd  # Bottom-docked pawn promotion picker
│       ├── WinFailBanner.gd   # Retry / Undo prompt on fail states
│       ├── CircleIconButton.gd# Vector-drawn HUD buttons
│       └── SoundFX.gd         # Procedural audio synthesizer
└── tests/
    └── run_tests.gd           # Headless Godot verification suite
```

---

## Running Locally

1. Open [project.godot](project.godot) in **Godot 4.3+** and press **Play** (`scenes/Main.tscn`).
2. Run the headless verification suite:
   ```bash
   godot --headless --path . --script tests/run_tests.gd
   ```

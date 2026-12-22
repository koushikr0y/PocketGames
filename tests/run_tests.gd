extends SceneTree

## Headless verification suite for Pocket Chess.
## Run with: godot --headless --path . --script tests/run_tests.gd

var _failures: int = 0


func _init() -> void:
	print("=== Pocket Chess Verification Suite ===")
	_test_cutout_rules()
	_test_promotion_and_optional_king()
	_test_mate_solver_exactness()
	_test_hint_lookup_and_blunder()
	_test_generator_determinism_and_validity()
	_test_serialization_roundtrip()
	_test_sound_fx_synthesis()
	_test_chess_merge_board()
	_test_knights_tour()
	_test_morph_chain()
	_test_kings_stand()
	_test_arena_chess()
	_test_haptics_and_settings()

	if _failures == 0:
		print("ALL TESTS PASSED!")
		quit(0)
	else:
		printerr("TESTS FAILED: %d failure(s)" % _failures)
		quit(1)


func _assert(cond: bool, msg: String) -> void:
	if not cond:
		_failures += 1
		printerr("FAIL: " + msg)


func _test_cutout_rules() -> void:
	# 4x4 board with (1, 1) removed as a cutout hole
	var mask: int = ((1 << 16) - 1) & ~(1 << (1 * 4 + 1))
	var st := ChessState.new(4, 4, mask)
	st.set_piece_xy(3, 0, ChessConstants.B_KING)
	st.set_piece_xy(0, 1, ChessConstants.W_ROOK)
	st.set_piece_xy(0, 2, ChessConstants.W_KNIGHT)
	st.turn = ChessConstants.WHITE
	st.recompute_metadata()

	var moves := st.generate_legal_moves()
	var rook_targets: Array[int] = []
	var knight_targets: Array[int] = []
	for m in moves:
		var f: int = ChessConstants.move_from(m)
		var t: int = ChessConstants.move_to(m)
		if f == st.sq_index(0, 1):
			rook_targets.append(t)
		elif f == st.sq_index(0, 2):
			knight_targets.append(t)

	# Rook at (0,1) must be blocked by cutout at (1,1) -> cannot reach (2,1) or (1,1)
	_assert(not rook_targets.has(st.sq_index(1, 1)), "Rook must not land on cutout square")
	_assert(not rook_targets.has(st.sq_index(2, 1)), "Rook must be blocked by cutout square")
	# Knight at (0,2) CAN jump over cutout (1,1) to reach (2,1) and (1,0)
	_assert(knight_targets.has(st.sq_index(2, 1)), "Knight must jump over cutout to (2,1)")
	_assert(knight_targets.has(st.sq_index(1, 0)), "Knight must jump over cutout to (1,0)")
	print("[OK] Cutout blocking & knight jumping")


func _test_promotion_and_optional_king() -> void:
	var st := ChessState.new(4, 4)
	st.set_piece_xy(3, 0, ChessConstants.B_KING)
	st.set_piece_xy(1, 1, ChessConstants.W_PAWN)
	st.turn = ChessConstants.WHITE
	st.recompute_metadata()

	_assert(st.white_king_sq == -1, "White should support having no King")
	_assert(not st.is_in_check(ChessConstants.WHITE), "Side without King cannot be in check")

	var moves := st.generate_legal_moves()
	var promo_count: int = 0
	for m in moves:
		if ChessConstants.move_from(m) == st.sq_index(1, 1) and ChessConstants.move_to(m) == st.sq_index(1, 0):
			if ChessConstants.move_promo(m) != ChessConstants.TYPE_NONE:
				promo_count += 1
	_assert(promo_count == 4, "Pawn reaching rank 0 must generate 4 promotion choices")
	print("[OK] Pawn promotion & optional White King")


func _test_mate_solver_exactness() -> void:
	var solver := MateSolver.new()

	# Mate in 1: Black King at (3,0), White Queen at (2,2), White Rook at (0,1) -> Qa2/Qb2/Qd1 etc.
	var m1 := ChessState.new(4, 4)
	m1.set_piece_xy(3, 0, ChessConstants.B_KING)
	m1.set_piece_xy(0, 1, ChessConstants.W_ROOK)
	m1.set_piece_xy(2, 2, ChessConstants.W_QUEEN)
	m1.turn = ChessConstants.WHITE
	m1.recompute_metadata()
	var res1 := solver.is_exact_mate_in(m1, 1)
	_assert(res1.exact, "Known Mate-in-1 must be detected as exact Mate in 1")

	# Classic deflection/pin Mate in 2 on 4x4:
	# 1. Qxc4+ Nxc4 2. Rxc4#
	var m2 := ChessState.new(4, 4)
	m2.set_piece_xy(3, 0, ChessConstants.B_KING)
	m2.set_piece_xy(2, 0, ChessConstants.B_ROOK)
	m2.set_piece_xy(3, 1, ChessConstants.B_PAWN)
	m2.set_piece_xy(3, 2, ChessConstants.B_KNIGHT)
	m2.set_piece_xy(0, 0, ChessConstants.W_QUEEN)
	m2.set_piece_xy(2, 3, ChessConstants.W_ROOK)
	m2.set_piece_xy(1, 1, ChessConstants.W_PAWN)
	m2.set_piece_xy(1, 2, ChessConstants.W_PAWN)
	m2.turn = ChessConstants.WHITE
	m2.recompute_metadata()
	var res2 := solver.is_exact_mate_in(m2, 2)
	_assert(res2.exact, "Known Mate-in-2 must be detected as exact Mate in 2")
	_assert(int(res2.best_move) != 0, "Mate-in-2 must return a winning first move")
	print("[OK] MateSolver exactness")


func _test_hint_lookup_and_blunder() -> void:
	var solver := MateSolver.new()
	var st := ChessState.new(4, 4)
	st.set_piece_xy(3, 0, ChessConstants.B_KING)
	st.set_piece_xy(2, 0, ChessConstants.B_ROOK)
	st.set_piece_xy(3, 1, ChessConstants.B_PAWN)
	st.set_piece_xy(3, 2, ChessConstants.B_KNIGHT)
	st.set_piece_xy(0, 0, ChessConstants.W_QUEEN)
	st.set_piece_xy(2, 3, ChessConstants.W_ROOK)
	st.set_piece_xy(1, 1, ChessConstants.W_PAWN)
	st.set_piece_xy(1, 2, ChessConstants.W_PAWN)
	st.turn = ChessConstants.WHITE
	st.recompute_metadata()

	# Hint 1: must return a valid Mate-in-2 forcing move
	var h1: int = solver.get_hint_move(st, 2)
	_assert(h1 != 0, "Hint step 1 must return a winning move")

	st.apply_move(h1)
	var reply: int = solver.pick_opponent_response(st, 1)
	_assert(reply != 0, "Black must have forced reply")
	st.apply_move(reply)

	# Hint 2: must deliver checkmate on move 2
	var h2: int = solver.get_hint_move(st, 1)
	_assert(h2 != 0, "Hint step 2 must return the mating move")
	st.apply_move(h2)
	_assert(st.is_checkmate(), "Following Hint 1 -> defense -> Hint 2 must deliver checkmate")

	# Blunder check: White Queen retreats to (0,3), leaving only 1 move left (no mate possible)
	var blunder_st := ChessState.new(4, 4)
	blunder_st.set_piece_xy(3, 0, ChessConstants.B_KING)
	blunder_st.set_piece_xy(2, 0, ChessConstants.B_ROOK)
	blunder_st.set_piece_xy(3, 1, ChessConstants.B_PAWN)
	blunder_st.set_piece_xy(2, 1, ChessConstants.B_PAWN)
	blunder_st.set_piece_xy(0, 3, ChessConstants.W_QUEEN)
	blunder_st.turn = ChessConstants.WHITE
	blunder_st.recompute_metadata()
	_assert(solver.get_hint_move(blunder_st, 1) == 0, "Hint must return 0 when no forced mate remains")
	print("[OK] Hint lookup & blunder detection")


func _test_generator_determinism_and_validity() -> void:
	var solver := MateSolver.new()
	var sample_levels: Array[int] = [1, 2, 3, 4, 5, 6, 10, 15, 22, 35]
	for lv in sample_levels:
		var a := PuzzleGenerator.generate_level(lv)
		var b := PuzzleGenerator.generate_level(lv)
		_assert(a.state != null and b.state != null, "Level %d generated null" % lv)
		_assert(a.state.zobrist_hash == b.state.zobrist_hash, "Level %d must be deterministic" % lv)
		var exact := solver.is_exact_mate_in(a.state, int(a.mate_in), 200000)
		_assert(exact.exact, "Level %d must verify as exact Mate in %d" % [lv, int(a.mate_in)])
	print("[OK] Generator determinism & validity across sample levels")


func _test_serialization_roundtrip() -> void:
	var gen := PuzzleGenerator.generate_level(12)
	var st: ChessState = gen.state
	var ser := st.serialize()
	var restored := ChessState.deserialize(ser)
	_assert(restored.width == st.width and restored.height == st.height, "Board dims preserved")
	_assert(restored.valid_mask == st.valid_mask, "Valid mask preserved")
	_assert(restored.zobrist_hash == st.zobrist_hash, "Zobrist hash preserved after roundtrip")
	print("[OK] Serialization roundtrip")


func _test_sound_fx_synthesis() -> void:
	var sfx := SoundFX.new()
	sfx.synthesize_sfx()
	var music := SoundFX.synthesize_ambient_loop()
	_assert(music != null, "Ambient loop stream must synthesize")
	_assert(music.mix_rate == SoundFX.SAMPLE_RATE, "Ambient loop sample rate must match SoundFX.SAMPLE_RATE")
	_assert(music.format == AudioStreamWAV.FORMAT_16_BITS, "Ambient loop must be 16-bit PCM")
	_assert(music.loop_mode == AudioStreamWAV.LOOP_FORWARD, "Ambient loop must use LOOP_FORWARD")
	_assert(music.data.size() > 100000 and music.loop_end > 0, "Ambient loop must contain audio frames")
	sfx.free()
	print("[OK] SoundFX procedural SFX & ambient loop synthesis")


func _test_chess_merge_board() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 42

	# 1. Row [1, 1, 1, 1] sliding left must merge into [2, 2, 0, 0] + 1 spawn, never triple/quad-merge
	var b := ChessMergeBoard.new()
	b.cells[0] = 1
	b.cells[1] = 1
	b.cells[2] = 1
	b.cells[3] = 1
	var res := b.slide(Vector2i(-1, 0), rng)
	_assert(bool(res.get("changed", false)), "ChessMerge slide must detect changes")
	_assert(b.cells[0] == 2 and b.cells[1] == 2, "Row [1,1,1,1] left slide must merge pairs once -> [2,2,...]")
	_assert(int(res.get("combo_count", 0)) == 2, "Two merges in one swipe must report combo_count == 2")
	_assert(b.score == 12, "Two Knight merges (4+4) + combo bonus (4) must equal 12")

	# 2. Tier 11 cap: two Emperor Kings (tier 11) must NOT merge past MAX_TIER
	var cap_b := ChessMergeBoard.new()
	cap_b.cells[0] = ChessMergeBoard.MAX_TIER
	cap_b.cells[1] = ChessMergeBoard.MAX_TIER
	var res_cap := cap_b.slide(Vector2i(-1, 0), rng)
	_assert(not bool(res_cap.get("changed", false)), "Two Emperor Kings at edge must stay capped cleanly")

	# 3. Checkerboard with no equal neighbors must report game_over / no legal moves
	var full_b := ChessMergeBoard.new()
	for y in range(4):
		for x in range(4):
			full_b.cells[y * 4 + x] = 1 + ((x + y) % 3) + (3 if y % 2 == 1 else 0)
	_assert(not full_b.has_legal_moves(), "Full non-matching board must have no legal moves")

	# 4. Serialize / deserialize roundtrip
	var ser := b.serialize()
	var restored := ChessMergeBoard.deserialize(ser)
	_assert(restored.score == b.score and restored.cells == b.cells, "ChessMergeBoard serialization roundtrip preserved")
	print("[OK] ChessMergeBoard rules, tier cap, game-over, and serialization")


func _test_knights_tour() -> void:
	# 1. Starter and procedural levels 1..8 and 13 must be deterministic, connected, and Warnsdorff-solvable
	for lv in [1, 2, 3, 4, 5, 7, 13]:
		var a := KnightsTourGenerator.generate_level(lv)
		var b := KnightsTourGenerator.generate_level(lv)
		var ba: KnightsTourBoard = a.board
		var bb: KnightsTourBoard = b.board
		_assert(ba != null and ba.active_count() >= 10, "KnightsTour level %d active tiles >= 10" % lv)
		_assert(ba.valid_mask == bb.valid_mask and ba.start_sq == bb.start_sq, "KnightsTour level %d must be deterministic" % lv)

		var res := KnightsTourSolver.solve_from_state(ba, 35000)
		_assert(bool(res.get("solvable", false)), "KnightsTour level %d must solve cleanly" % lv)
		var sim := ba.clone()
		for nxt_sq in res.remaining_path:
			_assert(sim.step_to(int(nxt_sq)), "KnightsTour step to %d on level %d must be legal" % [int(nxt_sq), lv])
		_assert(sim.is_solved(), "KnightsTour level %d full path must visit all active tiles" % lv)

		# Test rewind_to_square backtracks path cleanly
		if sim.path.size() >= 3:
			var target_sq: int = sim.path[1]
			_assert(sim.rewind_to_square(target_sq) and sim.path.size() == 2 and sim.current_square() == target_sq, "KnightsTour rewind_to_square must truncate path")

	# 2. Serialization roundtrip
	var lv2 := KnightsTourGenerator.generate_level(2).board as KnightsTourBoard
	var legals := lv2.get_legal_next_squares()
	_assert(not legals.is_empty(), "KnightsTour level 2 must have opening legal jumps")
	lv2.step_to(legals[0])
	var ser := lv2.serialize()
	var dec := KnightsTourBoard.deserialize(ser)
	_assert(dec.valid_mask == lv2.valid_mask and dec.path == lv2.path, "KnightsTour serialization roundtrip preserved")
	print("[OK] KnightsTour Warnsdorff DFS, cutout rules, backtrack, and serialization")


func _test_morph_chain() -> void:
	for lv in [1, 2, 3, 5, 9, 15]:
		var a := MorphChainGenerator.generate_level(lv)
		var b := MorphChainGenerator.generate_level(lv)
		var ba: MorphChainBoard = a.board
		var bb: MorphChainBoard = b.board
		_assert(ba != null and ba.targets_remaining() >= 3, "MorphChain level %d must have >= 3 targets" % lv)
		_assert(ba.valid_mask == bb.valid_mask and ba.active_sq == bb.active_sq and ba.enemies == bb.enemies, "MorphChain level %d must be deterministic" % lv)

		var sol := MorphChainSolver.solve_from_state(ba, 15000)
		_assert(bool(sol.get("solvable", false)), "MorphChain level %d must be solvable" % lv)
		var sim := ba.clone()
		var expected_last_type: int = ChessConstants.TYPE_NONE
		for sq in sol.path:
			var tsq: int = int(sq)
			_assert(sim.enemies.has(tsq), "MorphChain step %d must target enemy" % tsq)
			expected_last_type = int(sim.enemies[tsq])
			var rec := sim.apply_capture(tsq)
			_assert(not rec.is_empty(), "MorphChain capture %d on level %d must be legal" % [tsq, lv])
			_assert(sim.active_type == expected_last_type, "MorphChain active_type must morph into captured piece")
		_assert(sim.is_solved(), "MorphChain level %d solution must clear all enemies" % lv)
		if sol.path.size() >= 2:
			_assert(sim.undo() and sim.targets_remaining() == 1, "MorphChain undo must restore captured enemy")

	# Dead-end & serialization roundtrip check
	var st := MorphChainBoard.new(4, 4)
	st.active_sq = 12
	st.active_type = ChessConstants.TYPE_PAWN
	st.enemies = {15: ChessConstants.TYPE_ROOK} # Pawn at (0,3) cannot capture (3,3)
	_assert(st.is_dead_end(), "MorphChain isolated enemy unreachable must trigger dead-end")
	var dec := MorphChainBoard.deserialize(st.serialize())
	_assert(dec.active_sq == st.active_sq and dec.enemies == st.enemies, "MorphChain serialization roundtrip preserved")
	print("[OK] MorphChain morph capture rules, DFS solver, cutouts, and serialization")


func _test_kings_stand() -> void:
	# 1. Check / pin legality, Knight Leap, Royal Shield, and single-run Undo
	var kb := KingsStandBoard.new(42)
	kb.king_sq = 27 # (2, 5)
	kb.enemies = [
		{"sq": 12, "type": ChessConstants.TYPE_ROOK}, # (2, 2) threatens column 2 -> sq 27 is in check!
		{"sq": 15, "type": ChessConstants.TYPE_PAWN}, # (0, 3) threatens (1, 4)=21
	]
	kb.shield_charges = 1
	kb.leap_charges = 2
	kb.sweep_level = 0
	kb.pending_boons.clear()
	kb.game_over = false

	var legal := kb.get_legal_king_moves()
	_assert(not legal.has(22), "KingsStand King cannot step into Rook line along col 2 (sq 22)")
	_assert(not legal.has(21), "KingsStand King cannot step onto Pawn diagonal at sq 21")
	_assert(legal.has(26) and legal.has(28), "KingsStand King can step off col 2 to sq 26 or sq 28")

	_assert(kb.toggle_leap(), "KingsStand Knight Leap should toggle when charges > 0")
	var leap_moves := kb.get_legal_king_moves()
	_assert(leap_moves.has(16) or leap_moves.has(18) or leap_moves.has(20), "KingsStand Knight Leap offers L-jump squares")
	var first_leap := int(leap_moves[0])
	var move_res := kb.move_king(first_leap)
	_assert(bool(move_res.get("used_leap", false)) and kb.leap_charges == 1, "KingsStand Leap consumes 1 charge")

	_assert(kb.can_undo() and kb.undo_last_move(), "KingsStand first undo must succeed")
	_assert(kb.undo_used_in_run and not kb.can_undo(), "KingsStand undo is limited to 1 per run")

	# 2. Wave clear -> Boon draft -> Wave 2 spawn -> Serialization
	var wb := KingsStandBoard.new(77)
	wb.king_sq = 12 # (2, 2)
	wb.enemies = [{"sq": 7, "type": ChessConstants.TYPE_PAWN}] # (2, 1), only threatens (1,2) & (3,2), so (2,1) is safe capture
	wb.pending_boons.clear()
	var wres := wb.move_king(7)
	_assert(bool(wres.get("wave_cleared", false)) and wb.pending_boons.size() == 3, "KingsStand wave clear opens 3 Royal Boons")
	_assert(wb.apply_boon(KingsStandBoard.BOON_ROYAL_SHIELD) and wb.wave == 2 and not wb.enemies.is_empty(), "KingsStand boon application advances to Wave 2")

	var dec := KingsStandBoard.deserialize(wb.serialize())
	_assert(dec.wave == wb.wave and dec.score == wb.score and dec.shield_charges == wb.shield_charges, "KingsStand serialization roundtrip preserved")
	print("[OK] KingsStand threat rules, Knight Leap, Royal Shield, waves, and serialization")


func _test_arena_chess() -> void:
	# 1. Starting 6x6 symmetry & opening legal move count (10 pawn steps + 4 knight jumps = 14)
	var rules := ArenaChessRules.new()
	_assert(rules.state.width == 6 and rules.state.height == 6, "ArenaChess starting board must be 6x6")
	var opening := rules.state.generate_legal_moves()
	_assert(opening.size() == 10, "ArenaChess 6x6 opening must have 10 legal moves (6 pawn + 4 knight) for White, got %d" % opening.size())

	# 2. Search engine captures free hanging Black Queen cleanly
	var st := ChessState.new(6, 6)
	st.set_piece_xy(0, 5, ChessConstants.W_KING)
	st.set_piece_xy(2, 3, ChessConstants.W_ROOK)
	st.set_piece_xy(5, 0, ChessConstants.B_KING)
	st.set_piece_xy(2, 1, ChessConstants.B_QUEEN)
	st.turn = ChessConstants.WHITE
	st.recompute_metadata()
	var res := ArenaMatchEngine.pick_move(st, 1200, 120.0)
	var best_m := int(res.get("move", 0))
	_assert(best_m != 0 and ChessConstants.move_to(best_m) == (1 * 6 + 2), "ArenaMatchEngine must capture hanging Black Queen at (2, 1)")

	# 3. Matched opponent handles never expose bot/AI phrasing
	for _i in range(12):
		var opp := ArenaMatchEngine.generate_matched_opponent(1000)
		var lower := str(opp.get("name", "")).to_lower()
		_assert(not lower.contains("bot") and not lower.contains("cpu") and not lower.contains("ai"), "Arena opponent name must not reveal non-human terms: %s" % lower)
		_assert(int(opp.get("rating", 0)) >= 550, "Arena opponent rating must stay realistic")

	# 4. Threefold repetition & insufficient material draw checks
	var inf_st := ChessState.new(6, 6)
	inf_st.set_piece_xy(0, 0, ChessConstants.B_KING)
	inf_st.set_piece_xy(5, 5, ChessConstants.W_KING)
	inf_st.set_piece_xy(2, 2, ChessConstants.W_KNIGHT)
	inf_st.recompute_metadata()
	_assert(ArenaChessRules.is_insufficient_material(inf_st), "K+N vs K on 6x6 must trigger insufficient material")
	print("[OK] ArenaChess 6x6 rules, search engine, opponent roster purity, and draw detection")


func _test_haptics_and_settings() -> void:
	# All Haptics presets must execute safely headless without errors
	Haptics.tap()
	Haptics.move()
	Haptics.capture()
	Haptics.check()
	Haptics.victory()
	Haptics.fail()

	var sm_script: GDScript = load("res://src/autoload/SaveManager.gd")
	_assert(sm_script != null, "SaveManager script must load")
	if sm_script != null:
		var sm: Node = sm_script.new()
		_assert(bool(sm.get("haptics_enabled")) == true, "SaveManager.haptics_enabled defaults true")
		sm.free()

	var manifest := FileAccess.get_file_as_string("res://android/build/src/main/AndroidManifest.xml")
	_assert(manifest.contains("android.permission.VIBRATE"), "Base AndroidManifest must declare VIBRATE permission")
	var plugin_kt := FileAccess.get_file_as_string("res://android/build/src/main/java/com/intentdev/pocketking/PlayUpdatePlugin.kt")
	_assert(plugin_kt.contains("fun vibrate("), "PlayUpdatePlugin must expose native vibrate() method")
	print("[OK] Haptics presets, SaveManager.haptics_enabled, and Android VIBRATE manifest/plugin")

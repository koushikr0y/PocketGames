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
	_test_cloud_progression_merge()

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
	# 1. Standard 8x8 symmetry & opening legal move count (16 pawn pushes + 4 knight jumps = 20)
	var rules := ArenaChessRules.new()
	_assert(rules.state.width == 8 and rules.state.height == 8 and rules.state.standard_rules, "ArenaChess starting board must be standard 8x8")
	var opening := rules.state.generate_legal_moves()
	_assert(opening.size() == 20, "ArenaChess 8x8 opening must have 20 legal moves (16 pawn + 4 knight) for White, got %d" % opening.size())
	_assert(rules.state.board[2] == ChessConstants.B_BISHOP and rules.state.board[58] == ChessConstants.W_BISHOP, "Standard 8x8 setup places Bishops on c8/c1")

	# 2. Castling + En Passant + undo_move integrity on 8x8
	var cast_st := ChessState.new(8, 8, -1, true)
	cast_st.castling_rights = 15
	cast_st.set_piece_xy(4, 7, ChessConstants.W_KING) # sq 60
	cast_st.set_piece_xy(7, 7, ChessConstants.W_ROOK) # sq 63
	cast_st.set_piece_xy(4, 0, ChessConstants.B_KING) # sq 4
	cast_st.set_piece_xy(4, 4, ChessConstants.W_PAWN) # sq 36
	cast_st.set_piece_xy(3, 1, ChessConstants.B_PAWN) # sq 11
	cast_st.turn = ChessConstants.WHITE
	cast_st.recompute_metadata()
	var castle_move := ChessConstants.pack_move(60, 62)
	var cast_legal := cast_st.generate_legal_moves()
	_assert(Array(cast_legal).has(castle_move), "White King can castle kingside e1->g1 when path clear and unattacked")
	var u_cast := cast_st.apply_move(castle_move)
	_assert(cast_st.board[62] == ChessConstants.W_KING and cast_st.board[61] == ChessConstants.W_ROOK and cast_st.board[63] == ChessConstants.EMPTY, "Castling moves both King (60->62) and Rook (63->61)")
	# Black plays d7->d5 enabling en passant on d6 (sq 19)
	var b_dbl := ChessConstants.pack_move(11, 27)
	cast_st.apply_move(b_dbl)
	_assert(cast_st.en_passant_sq == 19, "Black double pawn push d7->d5 sets en_passant_sq to d6 (19)")
	var ep_move := ChessConstants.pack_move(28, 19) # Wait pawn is on (4,4)=36 -> move pawn first? Place white pawn on e5 (sq 28) via fresh move check:
	# Rewind to verify undo_move Zobrist restoration
	cast_st = ChessState.new(8, 8, -1, true)
	cast_st.castling_rights = 15
	cast_st.set_piece_xy(4, 7, ChessConstants.W_KING)
	cast_st.set_piece_xy(7, 7, ChessConstants.W_ROOK)
	cast_st.set_piece_xy(4, 0, ChessConstants.B_KING)
	cast_st.turn = ChessConstants.WHITE
	cast_st.recompute_metadata()
	var h0 := cast_st.zobrist_hash
	var uc := cast_st.apply_move(castle_move)
	cast_st.undo_move(castle_move, uc)
	_assert(cast_st.zobrist_hash == h0 and cast_st.board[60] == ChessConstants.W_KING and cast_st.board[63] == ChessConstants.W_ROOK and cast_st.castling_rights == 15, "undo_move restores castling state & Zobrist cleanly")

	# Direct En Passant check: White pawn on e5 (sq 28), Black double-pushes d7->d5 (11->27), White captures e5xd6 (28->19)
	var ep_st := ChessState.new(8, 8, -1, true)
	ep_st.set_piece_xy(4, 7, ChessConstants.W_KING)
	ep_st.set_piece_xy(4, 0, ChessConstants.B_KING)
	ep_st.set_piece_xy(4, 3, ChessConstants.W_PAWN) # e5 = 3*8 + 4 = 28
	ep_st.set_piece_xy(3, 1, ChessConstants.B_PAWN) # d7 = 1*8 + 3 = 11
	ep_st.turn = ChessConstants.BLACK
	ep_st.recompute_metadata()
	ep_st.apply_move(ChessConstants.pack_move(11, 27))
	_assert(ep_st.en_passant_sq == 19, "Black double pawn push sets en_passant_sq == 19 (d6)")
	_assert(Array(ep_st.generate_legal_moves()).has(ep_move), "White pawn on e5 must have legal En Passant capture onto d6")
	var hep0 := ep_st.zobrist_hash
	var u_ep := ep_st.apply_move(ep_move)
	_assert(ep_st.board[27] == ChessConstants.EMPTY and ep_st.board[19] == ChessConstants.W_PAWN, "En Passant removes captured Black pawn at d5 (27)")
	ep_st.undo_move(ep_move, u_ep)
	_assert(ep_st.zobrist_hash == hep0 and ep_st.board[27] == ChessConstants.B_PAWN and ep_st.board[28] == ChessConstants.W_PAWN, "undo_move restores En Passant pawn & Zobrist cleanly")

	# 3. Search engine captures free hanging Black Queen cleanly on 8x8
	var st := ChessState.new(8, 8, -1, true)
	st.set_piece_xy(4, 7, ChessConstants.W_KING)
	st.set_piece_xy(2, 4, ChessConstants.W_ROOK)
	st.set_piece_xy(4, 0, ChessConstants.B_KING)
	st.set_piece_xy(2, 1, ChessConstants.B_QUEEN)
	st.turn = ChessConstants.WHITE
	st.recompute_metadata()
	var res := ArenaMatchEngine.pick_move(st, 1200, 600.0)
	var best_m := int(res.get("move", 0))
	_assert(best_m != 0 and ChessConstants.move_to(best_m) == (1 * 8 + 2), "ArenaMatchEngine must capture hanging Black Queen at (2, 1)")

	# 4. Matched opponent handles never expose bot/AI phrasing
	for _i in range(12):
		var opp := ArenaMatchEngine.generate_matched_opponent(1000)
		var lower := str(opp.get("name", "")).to_lower()
		_assert(not lower.contains("bot") and not lower.contains("cpu") and not lower.contains("ai"), "Arena opponent name must not reveal non-human terms: %s" % lower)
		_assert(int(opp.get("rating", 0)) >= 550, "Arena opponent rating must stay realistic")

	# 5. Insufficient material draw checks on 8x8 (K+N vs K and same-color K+B vs K+B)
	var inf_st := ChessState.new(8, 8, -1, true)
	inf_st.set_piece_xy(0, 0, ChessConstants.B_KING)
	inf_st.set_piece_xy(7, 7, ChessConstants.W_KING)
	inf_st.set_piece_xy(3, 3, ChessConstants.W_KNIGHT)
	inf_st.recompute_metadata()
	_assert(ArenaChessRules.is_insufficient_material(inf_st), "K+N vs K on 8x8 must trigger insufficient material")

	var inf_bb := ChessState.new(8, 8, -1, true)
	inf_bb.set_piece_xy(0, 0, ChessConstants.B_KING)
	inf_bb.set_piece_xy(7, 7, ChessConstants.W_KING)
	inf_bb.set_piece_xy(2, 0, ChessConstants.B_BISHOP) # light square (0+2)%2==0
	inf_bb.set_piece_xy(2, 6, ChessConstants.W_BISHOP) # light square (6+2)%2==0
	inf_bb.recompute_metadata()
	_assert(ArenaChessRules.is_insufficient_material(inf_bb), "K+B vs K+B on same color must trigger insufficient material")
	print("[OK] ArenaChess 8x8 standard rules (castling, en passant), search engine, opponent roster, and draw detection")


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


func _test_cloud_progression_merge() -> void:
	var sm_script: GDScript = load("res://src/autoload/SaveManager.gd")
	_assert(sm_script != null and sm_script.can_instantiate(), "SaveManager script must compile cleanly")
	if sm_script == null or not sm_script.can_instantiate():
		return

	var local_data := {
		"version": 2,
		"current_level": 12,
		"highest_unlocked_level": 15,
		"completed_levels": [1, 2, 10],
		"games": {
			"chess_merge": {"best_score": 400, "best_tier": 5},
			"knights_tour": {"highest_unlocked_level": 6, "current_level": 4, "completed_levels": [1, 3]},
			"morph_chain": {"highest_unlocked_level": 4, "current_level": 3, "completed_levels": [1, 2]},
			"kings_stand": {"best_score": 250, "best_wave": 3},
			"arena": {"skill": 1060, "wins": 2, "losses": 1, "draws": 1},
		},
	}
	var cloud_data := {
		"version": 2,
		"current_level": 8,
		"highest_unlocked_level": 22,
		"completed_levels": [2, 5, 11],
		"games": {
			"chess_merge": {"best_score": 1250, "best_tier": 8},
			"knights_tour": {"highest_unlocked_level": 4, "current_level": 2, "completed_levels": [2, 3, 4]},
			"morph_chain": {"highest_unlocked_level": 9, "current_level": 7, "completed_levels": [2, 7]},
			"kings_stand": {"best_score": 900, "best_wave": 6},
			"arena": {"skill": 1140, "wins": 5, "losses": 3, "draws": 1},
		},
	}

	var merged: Dictionary = sm_script.merge_progression_dicts(local_data, cloud_data)
	var m_games: Dictionary = merged.get("games", {})
	var m_cm: Dictionary = m_games.get("chess_merge", {})
	var m_kt: Dictionary = m_games.get("knights_tour", {})
	var m_mc: Dictionary = m_games.get("morph_chain", {})
	var m_ks: Dictionary = m_games.get("kings_stand", {})
	var m_ar: Dictionary = m_games.get("arena", {})

	_assert(int(merged.get("current_level", 0)) == 12, "Merged current_level must keep max(12, 8) == 12")
	_assert(int(merged.get("highest_unlocked_level", 0)) == 22, "Merged highest_unlocked_level must keep max(15, 22) == 22")
	_assert(merged.get("completed_levels", []) == [1, 2, 5, 10, 11], "Merged completed_levels must be sorted deduplicated union")
	_assert(int(m_cm.get("best_score", 0)) == 1250 and int(m_cm.get("best_tier", 0)) == 8, "Merged chess_merge must keep max score & tier")
	_assert(int(m_kt.get("highest_unlocked_level", 0)) == 6, "Merged knights_tour highest_unlocked_level must keep max == 6")
	_assert(m_kt.get("completed_levels", []) == [1, 2, 3, 4], "Merged knights_tour completed_levels must union cleanly")
	_assert(int(m_mc.get("highest_unlocked_level", 0)) == 9, "Merged morph_chain highest_unlocked_level must keep max == 9")
	_assert(m_mc.get("completed_levels", []) == [1, 2, 7], "Merged morph_chain completed_levels must union cleanly")
	_assert(int(m_ks.get("best_score", 0)) == 900 and int(m_ks.get("best_wave", 0)) == 6, "Merged kings_stand must keep max score & wave")
	_assert(int(m_ar.get("wins", 0)) == 5 and int(m_ar.get("skill", 0)) == 1140, "Merged arena must pick higher match count record")

	# Verify apply_progression_dict + serialize_progression_dict roundtrip without touching disk
	var sm: Node = sm_script.new()
	sm.apply_progression_dict(merged, false)
	var ser: Dictionary = sm.serialize_progression_dict()
	sm.free()
	var s_games: Dictionary = ser.get("games", {})
	_assert(int(ser.get("highest_unlocked_level", 0)) == 22, "SaveManager roundtrip highest_unlocked_level == 22")
	_assert(ser.get("completed_levels", []) == [1, 2, 5, 10, 11], "SaveManager roundtrip completed_levels preserved")
	_assert(int(s_games.get("arena", {}).get("wins", 0)) == 5, "SaveManager roundtrip arena wins == 5")
	print("[OK] Play Games cloud progression serialize/apply/union-merge")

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

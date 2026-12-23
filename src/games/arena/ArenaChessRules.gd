@warning_ignore("integer_division")
class_name ArenaChessRules
extends RefCounted

## Standard 8x8 Chess (R N B Q K B N R + 8 Pawns)
## rule tracker supporting castling, en passant, promotions, 3-fold repetition, 50-move, and insufficient material draws.

const BACK_RANK: Array[int] = [
	ChessConstants.TYPE_ROOK,
	ChessConstants.TYPE_KNIGHT,
	ChessConstants.TYPE_BISHOP,
	ChessConstants.TYPE_QUEEN,
	ChessConstants.TYPE_KING,
	ChessConstants.TYPE_BISHOP,
	ChessConstants.TYPE_KNIGHT,
	ChessConstants.TYPE_ROOK,
]

var state: ChessState
var halfmove_clock: int = 0
var position_counts: Dictionary = {} # int zobrist_hash -> int count
var captured_by_white: Array[int] = [] # Black piece types captured
var captured_by_black: Array[int] = [] # White piece types captured
var move_count: int = 0


func _init() -> void:
	reset()


func reset() -> void:
	state = create_starting_state()
	halfmove_clock = 0
	move_count = 0
	captured_by_white.clear()
	captured_by_black.clear()
	position_counts.clear()
	position_counts[state.zobrist_hash] = 1


static func create_starting_state() -> ChessState:
	var st := ChessState.new(8, 8, -1, true)
	st.castling_rights = 15
	st.en_passant_sq = -1
	for col in range(8):
		var ptype: int = BACK_RANK[col]
		st.set_piece_xy(col, 0, ChessConstants.make_piece(ChessConstants.BLACK, ptype))
		st.set_piece_xy(col, 1, ChessConstants.B_PAWN)
		st.set_piece_xy(col, 6, ChessConstants.W_PAWN)
		st.set_piece_xy(col, 7, ChessConstants.make_piece(ChessConstants.WHITE, ptype))
	st.turn = ChessConstants.WHITE
	st.recompute_metadata()
	return st


func apply_move(m: int) -> Dictionary:
	var from_sq: int = ChessConstants.move_from(m)
	var to_sq: int = ChessConstants.move_to(m)
	var mover: int = state.board[from_sq]
	var mover_color: int = ChessConstants.piece_color(mover)
	var captured: int = state.board[to_sq]
	if captured == ChessConstants.EMPTY and state.standard_rules and (mover & 7) == ChessConstants.TYPE_PAWN and to_sq == state.en_passant_sq and state.en_passant_sq >= 0:
		captured = ChessConstants.make_piece(1 - mover_color, ChessConstants.TYPE_PAWN)

	if (mover & 7) == ChessConstants.TYPE_PAWN or captured != ChessConstants.EMPTY:
		halfmove_clock = 0
	else:
		halfmove_clock += 1

	if captured != ChessConstants.EMPTY:
		if mover_color == ChessConstants.WHITE:
			captured_by_white.append(captured & 7)
		else:
			captured_by_black.append(captured & 7)

	state.apply_move(m)
	move_count += 1
	position_counts[state.zobrist_hash] = int(position_counts.get(state.zobrist_hash, 0)) + 1

	var eval := evaluate_status()
	eval["from_sq"] = from_sq
	eval["to_sq"] = to_sq
	eval["captured"] = captured
	eval["mover"] = mover
	return eval


func evaluate_status() -> Dictionary:
	var legal := state.generate_legal_moves()
	var side_to_move: int = state.turn
	var in_chk: bool = state.is_in_check(side_to_move)

	if legal.is_empty():
		if in_chk:
			return {
				"status": "checkmate",
				"winner": 1 - side_to_move,
				"in_check": true,
				"reason": "Checkmate",
			}
		return {
			"status": "stalemate",
			"winner": -1,
			"in_check": false,
			"reason": "Stalemate",
		}

	if int(position_counts.get(state.zobrist_hash, 0)) >= 3:
		return {
			"status": "repetition",
			"winner": -1,
			"in_check": in_chk,
			"reason": "Threefold Repetition",
		}

	if halfmove_clock >= 100:
		return {
			"status": "fifty_move",
			"winner": -1,
			"in_check": in_chk,
			"reason": "50-Move Rule",
		}

	if is_insufficient_material(state):
		return {
			"status": "insufficient_material",
			"winner": -1,
			"in_check": in_chk,
			"reason": "Insufficient Material",
		}

	return {
		"status": "playing",
		"winner": -1,
		"in_check": in_chk,
		"reason": "",
	}


static func is_insufficient_material(st: ChessState) -> bool:
	var w_minors: Array[int] = []
	var b_minors: Array[int] = []
	var w_bishop_colors: Array[int] = []
	var b_bishop_colors: Array[int] = []
	for sq in range(st.width * st.height):
		var p: int = st.board[sq]
		if p == ChessConstants.EMPTY:
			continue
		var ptype := p & 7
		if ptype == ChessConstants.TYPE_KING:
			continue
		if ptype == ChessConstants.TYPE_PAWN or ptype == ChessConstants.TYPE_ROOK or ptype == ChessConstants.TYPE_QUEEN:
			return false
		var col := ChessConstants.piece_color(p)
		if col == ChessConstants.WHITE:
			w_minors.append(ptype)
			if ptype == ChessConstants.TYPE_BISHOP:
				w_bishop_colors.append(((sq / st.width) + (sq % st.width)) % 2)
		else:
			b_minors.append(ptype)
			if ptype == ChessConstants.TYPE_BISHOP:
				b_bishop_colors.append(((sq / st.width) + (sq % st.width)) % 2)
	var total_minors: int = w_minors.size() + b_minors.size()
	if total_minors <= 1:
		return true
	# K+B vs K+B on same color squares cannot force mate
	if w_minors.size() == 1 and b_minors.size() == 1 and w_bishop_colors.size() == 1 and b_bishop_colors.size() == 1:
		return w_bishop_colors[0] == b_bishop_colors[0]
	return false

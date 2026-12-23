class_name ChessConstants
extends RefCounted

## Piece color constants.
const WHITE: int = 0
const BLACK: int = 1

## Piece type constants (1..6).
const TYPE_NONE: int = 0
const TYPE_PAWN: int = 1
const TYPE_KNIGHT: int = 2
const TYPE_BISHOP: int = 3
const TYPE_ROOK: int = 4
const TYPE_QUEEN: int = 5
const TYPE_KING: int = 6

## Combined piece encodings stored in ChessState.board (0..14).
const EMPTY: int = 0
const W_PAWN: int = 1
const W_KNIGHT: int = 2
const W_BISHOP: int = 3
const W_ROOK: int = 4
const W_QUEEN: int = 5
const W_KING: int = 6

const B_PAWN: int = 9
const B_KNIGHT: int = 10
const B_BISHOP: int = 11
const B_ROOK: int = 12
const B_QUEEN: int = 13
const B_KING: int = 14

## Piece material values for move ordering and refutation scoring.
const PIECE_VALUES: Array[int] = [
	0,    # 0 EMPTY
	100,  # 1 W_PAWN
	320,  # 2 W_KNIGHT
	330,  # 3 W_BISHOP
	500,  # 4 W_ROOK
	900,  # 5 W_QUEEN
	20000 # 6 W_KING
]

## Knight move deltas.
const KNIGHT_DIRS: Array[Vector2i] = [
	Vector2i(-2, -1), Vector2i(-1, -2), Vector2i(1, -2), Vector2i(2, -1),
	Vector2i(-2, 1), Vector2i(-1, 2), Vector2i(1, 2), Vector2i(2, 1)
]

## Orthogonal rook deltas.
const ROOK_DIRS: Array[Vector2i] = [
	Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)
]

## Diagonal bishop deltas.
const BISHOP_DIRS: Array[Vector2i] = [
	Vector2i(1, 1), Vector2i(1, -1), Vector2i(-1, 1), Vector2i(-1, -1)
]

## 8-way king/queen deltas.
const QUEEN_DIRS: Array[Vector2i] = [
	Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1),
	Vector2i(1, 1), Vector2i(1, -1), Vector2i(-1, 1), Vector2i(-1, -1)
]

## Background theme palettes inspired by Pocket Chess levels.
const THEME_COLORS: Array[Color] = [
	Color("396b8c"), # Slate Blue
	Color("2e7569"), # Emerald Teal
	Color("873e3c"), # Crimson Terracotta
	Color("4c567a"), # Deep Indigo
	Color("6b5643"), # Warm Espresso
	Color("3c6b53"), # Forest Sage
	Color("6f486e"), # Plum Mauve
]

## Zobrist keys (initialized lazily once).
static var _zobrist_initialized: bool = false
static var zobrist_pieces: Array = [] # [64][15]
static var zobrist_turn: int = 0
static var zobrist_mask: int = 0
static var zobrist_castling: Array[int] = [] # [16]
static var zobrist_ep_file: Array[int] = [] # [8]


static func ensure_zobrist() -> void:
	if _zobrist_initialized:
		return
	_zobrist_initialized = true
	var rng := RandomNumberGenerator.new()
	rng.seed = 0x504F434B # "POCK"
	zobrist_pieces.resize(64)
	for sq in range(64):
		var row: Array[int] = []
		row.resize(15)
		for p in range(15):
			row[p] = (rng.randi() << 32) ^ rng.randi()
		zobrist_pieces[sq] = row
	zobrist_turn = (rng.randi() << 32) ^ rng.randi()
	zobrist_mask = (rng.randi() << 32) ^ rng.randi()
	zobrist_castling.resize(16)
	for cr in range(16):
		zobrist_castling[cr] = (rng.randi() << 32) ^ rng.randi()
	zobrist_ep_file.resize(8)
	for f in range(8):
		zobrist_ep_file[f] = (rng.randi() << 32) ^ rng.randi()


static func make_piece(color: int, ptype: int) -> int:
	if ptype == TYPE_NONE:
		return EMPTY
	return ptype if color == WHITE else (ptype + 8)


static func piece_color(piece: int) -> int:
	return WHITE if piece < 8 else BLACK


static func piece_type(piece: int) -> int:
	return piece & 7


static func piece_value(piece: int) -> int:
	return PIECE_VALUES[piece & 7]


static func piece_texture_path(piece: int) -> String:
	match piece:
		W_PAWN: return "res://assets/pieces/w_pawn.png"
		W_KNIGHT: return "res://assets/pieces/w_knight.png"
		W_BISHOP: return "res://assets/pieces/w_bishop.png"
		W_ROOK: return "res://assets/pieces/w_rook.png"
		W_QUEEN: return "res://assets/pieces/w_queen.png"
		W_KING: return "res://assets/pieces/w_king.png"
		B_PAWN: return "res://assets/pieces/b_pawn.png"
		B_KNIGHT: return "res://assets/pieces/b_knight.png"
		B_BISHOP: return "res://assets/pieces/b_bishop.png"
		B_ROOK: return "res://assets/pieces/b_rook.png"
		B_QUEEN: return "res://assets/pieces/b_queen.png"
		B_KING: return "res://assets/pieces/b_king.png"
	return ""


static func pack_move(from_sq: int, to_sq: int, promo_type: int = TYPE_NONE) -> int:
	return (from_sq & 63) | ((to_sq & 63) << 6) | ((promo_type & 7) << 12)


static func move_from(m: int) -> int:
	return m & 63


static func move_to(m: int) -> int:
	return (m >> 6) & 63


static func move_promo(m: int) -> int:
	return (m >> 12) & 7

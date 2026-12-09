extends Node

## Autoload singleton managing deterministic puzzle caching and background WorkerThreadPool pre-generation.

const CACHE_PATH: String = "user://level_cache.json"
const GENERATOR_VERSION: int = 1
const PREFETCH_AHEAD: int = 2
const MAX_CACHE_ENTRIES: int = 120

signal level_ready(level_num: int, level_data: Dictionary)

var _cache: Dictionary = {} # "level_num" -> serialized level dict
var _in_flight: Dictionary = {} # level_num -> task_id
var _mutex: Mutex = Mutex.new()


func _ready() -> void:
	ChessConstants.ensure_zobrist()
	_load_cache()


func _exit_tree() -> void:
	for task_id in _in_flight.values():
		WorkerThreadPool.wait_for_task_completion(int(task_id))
	_in_flight.clear()


func request_level(level_num: int) -> void:
	var lv: int = maxi(1, level_num)

	# Check cache first
	_mutex.lock()
	var cached: Variant = _cache.get(str(lv), null)
	_mutex.unlock()

	if cached is Dictionary:
		var hydrated := _hydrate_level(cached)
		level_ready.emit(lv, hydrated)
		prefetch_from(lv + 1)
		return

	# If already generating on a worker thread, let it finish and emit
	_mutex.lock()
	var already_running: bool = _in_flight.has(lv)
	_mutex.unlock()

	if not already_running:
		_start_generation_task(lv, true)

	prefetch_from(lv + 1)


func prefetch_from(start_level: int) -> void:
	for offset in range(PREFETCH_AHEAD):
		var lv: int = start_level + offset
		_mutex.lock()
		var exists: bool = _cache.has(str(lv)) or _in_flight.has(lv)
		_mutex.unlock()
		if not exists:
			_start_generation_task(lv, false)


func get_cached_sync(level_num: int) -> Dictionary:
	var lv: int = maxi(1, level_num)
	_mutex.lock()
	var cached: Variant = _cache.get(str(lv), null)
	_mutex.unlock()
	if cached is Dictionary:
		return _hydrate_level(cached)

	var generated := PuzzleGenerator.generate_level(lv)
	var serialized := _serialize_level(generated)
	_store_in_cache(lv, serialized)
	return generated


func _start_generation_task(level_num: int, emit_when_done: bool) -> void:
	_mutex.lock()
	if _in_flight.has(level_num):
		_mutex.unlock()
		return
	var task_id: int = WorkerThreadPool.add_task(
		_worker_generate.bind(level_num, emit_when_done),
		emit_when_done,
		"GenerateLevel_%d" % level_num
	)
	_in_flight[level_num] = task_id
	_mutex.unlock()


func _worker_generate(level_num: int, emit_when_done: bool) -> void:
	var generated: Dictionary = PuzzleGenerator.generate_level(level_num)
	var serialized: Dictionary = _serialize_level(generated)
	_store_in_cache(level_num, serialized)

	_mutex.lock()
	_in_flight.erase(level_num)
	_mutex.unlock()

	if emit_when_done:
		call_deferred("_emit_ready", level_num, generated)


func _emit_ready(level_num: int, generated: Dictionary) -> void:
	level_ready.emit(level_num, generated)


func _store_in_cache(level_num: int, serialized: Dictionary) -> void:
	_mutex.lock()
	_cache[str(level_num)] = serialized
	# Trim oldest entries if cache grows huge
	if _cache.size() > MAX_CACHE_ENTRIES:
		var keys: Array = _cache.keys()
		keys.sort_custom(func(a, b): return int(a) < int(b))
		while _cache.size() > MAX_CACHE_ENTRIES and not keys.is_empty():
			var oldest: Variant = keys.pop_front()
			if int(oldest) != level_num:
				_cache.erase(oldest)
	_mutex.unlock()
	call_deferred("_save_cache")


func _serialize_level(data: Dictionary) -> Dictionary:
	var st: ChessState = data.state
	return {
		"level": int(data.level),
		"mate_in": int(data.mate_in),
		"theme_index": int(data.theme_index),
		"state": st.serialize(),
	}


func _hydrate_level(data: Dictionary) -> Dictionary:
	return {
		"level": int(data.level),
		"mate_in": int(data.mate_in),
		"theme_index": int(data.theme_index),
		"state": ChessState.deserialize(data.state),
	}


func _load_cache() -> void:
	if not FileAccess.file_exists(CACHE_PATH):
		return
	var file := FileAccess.open(CACHE_PATH, FileAccess.READ)
	if file == null:
		return
	var parsed: Variant = JSON.parse_string(file.get_as_text())
	file.close()
	if not (parsed is Dictionary):
		return
	if int(parsed.get("version", 0)) != GENERATOR_VERSION:
		return
	var entries: Variant = parsed.get("entries", {})
	if entries is Dictionary:
		_cache = entries


func _save_cache() -> void:
	_mutex.lock()
	var payload: Dictionary = {
		"version": GENERATOR_VERSION,
		"entries": _cache.duplicate(),
	}
	_mutex.unlock()

	var file := FileAccess.open(CACHE_PATH, FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify(payload))
		file.close()

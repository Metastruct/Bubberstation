/**
 * Per-ckey library of player-authored sprite accessories.
 *
 * Layout:
 *   data/player_saves/<ckey[1]>/<ckey>/custom_accessories/index.json
 *   data/player_saves/<ckey[1]>/<ckey>/custom_accessories/<key>.json
 *
 * One file per variant, plus a small index. Deliberate: a document holds a full pixel grid
 * per direction per layer (tens of kilobytes), so keeping every player's documents resident
 * would cost hundreds of megabytes over a round. The library therefore keeps only the index
 * in memory and loads a document on demand, exactly when it is edited or baked. Baked icons
 * are tiny by comparison and are cached separately by content hash (see custom_accessory_registry).
 *
 * Writes go to a .tmp path and are copied into place, so a crash can never leave a
 * half-written document that would be loaded at spawn.
 */

GLOBAL_LIST_INIT(custom_accessory_libraries, list())

/// Get (or create) the library for a ckey. Never returns null for a valid ckey.
/proc/get_custom_accessory_library(ckey)
	if(!istext(ckey) || !length(ckey))
		return null
	var/datum/custom_accessory_library/library = GLOB.custom_accessory_libraries[ckey]
	if(isnull(library))
		// Safety valve: libraries hold only index metadata, but don't let them accumulate
		// without bound on a long round. Reloading one is a single small file read.
		if(length(GLOB.custom_accessory_libraries) >= CUSTOM_ACCESSORY_LIBRARY_CACHE_LIMIT)
			clear_custom_accessory_libraries()
		library = new(ckey)
		GLOB.custom_accessory_libraries[ckey] = library
	return library

/// Drop every cached library. Documents are never cached, so this is cheap; it exists so a
/// long round can't accumulate one index per player forever.
/proc/clear_custom_accessory_libraries()
	QDEL_LIST_ASSOC_VAL(GLOB.custom_accessory_libraries)

/datum/custom_accessory_library
	/// Owner. The library is shared by every character slot on this ckey.
	var/ckey
	/// Directory holding this library's files.
	var/directory
	/// Absolute path of the index file.
	var/index_path
	/// variant key -> list(feature_key, name, content_hash, seeded_from, created_at, updated_at)
	/// Metadata only: never the pixels.
	var/list/index = list()
	/// While an editor is open, this document shadows its on-disk copy, so every consumer
	/// (overlay resolution, organ creation, the preview) sees in-progress edits without any of
	/// them having to know an editor exists. Nothing is persisted until Apply.
	var/datum/custom_accessory_document/open_document

/datum/custom_accessory_library/New(ckey)
	src.ckey = ckey
	directory = "data/player_saves/[ckey[1]]/[ckey]/custom_accessories"
	index_path = "[directory]/index.json"
	load_index()

/datum/custom_accessory_library/Destroy()
	index = null
	return ..()

/// Path of one variant's document file.
/datum/custom_accessory_library/proc/document_path(key)
	if(!istext(key) || !length(key))
		return null
	// The key is always a server-generated md5; refuse anything else before it reaches a path.
	if(!findtext(key, GLOB.custom_accessory_key_regex))
		return null
	return "[directory]/[key].json"

// ---------------------------------------------------------------------------
// Index
// ---------------------------------------------------------------------------

/datum/custom_accessory_library/proc/load_index()
	if(!fexists(index_path))
		return TRUE
	var/text = rustg_file_read(index_path)
	if(!istext(text) || !length(text))
		return FALSE
	var/decoded
	try
		decoded = json_decode(text)
	catch(var/exception/error)
		stack_trace("custom_accessory_library: unreadable index at [index_path]: [error]")
		return FALSE
	if(!islist(decoded) || !islist(decoded["variants"]))
		return FALSE
	index = decoded["variants"]
	return TRUE

/datum/custom_accessory_library/proc/save_index()
	var/text = json_encode(list(
		"version" = CUSTOM_ACCESSORY_DOCUMENT_VERSION,
		"variants" = index,
	))
	custom_accessory_write_file_atomically(index_path, text)
	return TRUE

/// Write via a temp path so a crash can't leave a truncated file at `path`.
/proc/custom_accessory_write_file_atomically(path, text)
	var/temp_path = "[path].tmp"
	rustg_file_write(text, temp_path)
	fcopy(temp_path, path)
	fdel(temp_path)
	return fexists(path)

// ---------------------------------------------------------------------------
// Queries
// ---------------------------------------------------------------------------

/datum/custom_accessory_library/proc/count()
	return length(index)

/datum/custom_accessory_library/proc/get_entry(key)
	return index[key]

/datum/custom_accessory_library/proc/owns(key)
	return !isnull(index[key])

/// Every variant this player owns for a feature, as index entries. This is what the
/// preference dropdown lists; it never loads pixel data.
/datum/custom_accessory_library/proc/entries_for_feature(feature_key)
	. = list()
	if(!istext(feature_key) || !length(feature_key))
		return .
	for(var/key in index)
		var/list/entry = index[key]
		if(entry["feature_key"] == feature_key)
			.[key] = entry
	return .

// ---------------------------------------------------------------------------
// Documents
// ---------------------------------------------------------------------------

/// Load one variant's document from disk. Returns null if missing, unreadable or invalid.
/// Invalid documents are deliberately NOT repaired or dropped: the caller rejects them and
/// the file stays on disk for an admin to inspect.
/datum/custom_accessory_library/proc/fetch_document(key)
	// Unsaved editor work takes priority over the file.
	if(istype(open_document) && open_document.key == key)
		return open_document

	var/path = document_path(key)
	if(isnull(path) || !fexists(path))
		return null
	var/text = rustg_file_read(path)
	var/datum/custom_accessory_document/document = new()
	if(!document.from_json(text))
		qdel(document)
		return null
	// Ownership is part of the path, so a document claiming another ckey is a bug or tampering.
	if(document.ckey != ckey || document.key != key)
		qdel(document)
		return null
	return document

/// Persist one variant: the document file first, then the index. The index is only updated
/// once the document is safely on disk, so a failed write can't advertise a variant that
/// can't be loaded.
/datum/custom_accessory_library/proc/store_document(datum/custom_accessory_document/document)
	if(!istype(document))
		return FALSE
	if(document.ckey != ckey)
		return FALSE
	var/path = document_path(document.key)
	if(isnull(path))
		return FALSE

	var/existing = index[document.key]
	if(isnull(existing) && count() >= custom_accessories_max_variants())
		return FALSE

	document.updated_at = world.realtime
	document.regenerate_content_hash()
	if(!custom_accessory_write_file_atomically(path, document.to_json()))
		return FALSE

	if(isnull(document.created_at))
		document.created_at = document.updated_at

	index[document.key] = list(
		"feature_key" = document.feature_key,
		"name" = document.name,
		"content_hash" = document.content_hash,
		"seeded_from" = document.seeded_from,
		"created_at" = document.created_at,
		"updated_at" = document.updated_at,
	)
	return save_index()

/// Forget a variant, removing its file. Any character still pointing at it resolves to that
/// feature's stock default (the resolver returns null, callers fall back). The confirmation
/// for this belongs in the UI, which must warn about exactly that.
/datum/custom_accessory_library/proc/remove(key)
	if(!owns(key))
		return FALSE
	var/path = document_path(key)
	index -= key
	save_index()
	if(path && fexists(path))
		fdel(path)
	return TRUE

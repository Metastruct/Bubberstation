/// Custom Sprite Accessories - shared defines and configuration.
///
/// See ../README.md for the design contract. This file deliberately contains no
/// behaviour: it exists so the limits are defined in exactly one place and can be
/// referenced by the document, the library and the (future) editor UI.

/// Bumped whenever the on-disk document shape changes. See from_json() for migrations.
#define CUSTOM_ACCESSORY_DOCUMENT_VERSION 1

/// Hard cap on the longest canvas edge. Many parts (large ears, wings, tails) use 64x64
/// frames, so 32 made a large fraction of accessories unimportable. 64 covers those;
/// raising it further costs bake time and memory for little gain.
#define CUSTOM_ACCESSORY_MAX_CANVAS 64

/// How long painting must pause before the live preview rebuilds. Long enough to coalesce a
/// stroke (each rebuild bakes the art and re-flattens the body), short enough to feel live.
#define CUSTOM_ACCESSORY_PREVIEW_REFRESH_DELAY 0.6 SECONDS

/// Smallest canvas edge the editor will produce. BYOND draws an icon from its bottom-left corner,
/// so anything under one tile only occupies a corner of the character instead of being centred.
#define CUSTOM_ACCESSORY_MIN_CANVAS 32

/// Hard cap on frames per state. BYOND animates a multi-frame state natively, so this is the only
/// limit on authored animation. Sized off the real art: the longest shipped tail wag is 44 frames
/// (`m_waggingtail_easternd_*`), with 5-16 typical. Every frame costs width x height pixels in the
/// document and in the baked PNG, so the bake-rate limit remains the anti-abuse gate.
#define CUSTOM_ACCESSORY_MAX_FRAMES 48

/// Longest per-frame delay, in tenths of a second (DMI's unit). A frame held for longer is a frozen
/// animation, not an animation.
#define CUSTOM_ACCESSORY_MAX_FRAME_DELAY 60

/// Hard cap on how many layers (render layer x colour slot x inner) one variant may bake.
/// 5 render layers x 3 colour slots, plus an inner part, with headroom.
#define CUSTOM_ACCESSORY_MAX_LAYERS 24

/// Hard cap on how many custom variants a single ckey may own.
#define CUSTOM_ACCESSORY_MAX_VARIANTS 20

/// Hard cap on bake requests per ckey, per minute. Anti-abuse, not a gameplay limit.
#define CUSTOM_ACCESSORY_MAX_BAKES_PER_MINUTE 10

/// Maximum length of a player-chosen variant name.
#define CUSTOM_ACCESSORY_MAX_NAME_LENGTH 32

/// Fully transparent pixel, the sprite editor's empty value.
#define CUSTOM_ACCESSORY_TRANSPARENT "#00000000"

/// Pixel colours are #rrggbbaa (the sprite editor's native format), unlike the
/// 6-digit GLOB.is_color used for tint preferences.
GLOBAL_DATUM_INIT(custom_accessory_pixel_regex, /regex, regex("^#\[0-9a-fA-F]{8}$"))

/// Variant keys are server-generated md5 digests. Anything else is refused before it can
/// reach a filesystem path.
GLOBAL_DATUM_INIT(custom_accessory_key_regex, /regex, regex("^\[0-9a-f]{32}$"))

/// How many player libraries to keep resident. Each holds only index metadata (never pixels),
/// so this is a safety valve rather than a real budget.
#define CUSTOM_ACCESSORY_LIBRARY_CACHE_LIMIT 250

/// The colour slot suffixes a matrixed accessory can have, in index order.
GLOBAL_LIST_INIT(custom_accessory_color_slots, list("primary", "secondary", "tertiary"))

/// Enabled by default. Set to 0 in config to hard-disable the feature server-wide
/// (the editor, creation and rendering all gate on this).
/datum/config_entry/flag/custom_accessories_enabled
	default = TRUE

/datum/config_entry/number/custom_accessories_max_canvas
	default = CUSTOM_ACCESSORY_MAX_CANVAS
	integer = TRUE
	min_val = 8
	max_val = 128

/datum/config_entry/number/custom_accessories_max_variants
	default = CUSTOM_ACCESSORY_MAX_VARIANTS
	integer = TRUE
	min_val = 1
	max_val = 200

/datum/config_entry/number/custom_accessories_max_bakes
	default = CUSTOM_ACCESSORY_MAX_BAKES_PER_MINUTE
	integer = TRUE
	min_val = 1
	max_val = 120

/// True when the feature is usable at all. Everything player-facing must gate on this.
/proc/custom_accessories_enabled()
	return CONFIG_GET(flag/custom_accessories_enabled)

/// The effective canvas limit, clamped into the hard range so a bad config value
/// can't produce absurd bakes.
/proc/custom_accessories_max_canvas()
	var/limit = CONFIG_GET(number/custom_accessories_max_canvas) || CUSTOM_ACCESSORY_MAX_CANVAS
	return clamp(limit, 8, 128)

/// The effective per-ckey variant limit.
/proc/custom_accessories_max_variants()
	return CONFIG_GET(number/custom_accessories_max_variants) || CUSTOM_ACCESSORY_MAX_VARIANTS

/// The effective per-ckey bake rate limit.
/proc/custom_accessories_max_bakes()
	return CONFIG_GET(number/custom_accessories_max_bakes) || CUSTOM_ACCESSORY_MAX_BAKES_PER_MINUTE

/// The directions a document of `dirs` directions actually bakes.
/proc/custom_accessory_dirs(dirs)
	return dirs == 1 ? list(SOUTH) : list(SOUTH, NORTH, EAST, WEST)

/// Whether a string is one of the valid matrixed colour slot suffixes.
/proc/custom_accessory_is_colour_slot(value)
	return istext(value) && (value in GLOB.custom_accessory_color_slots)

/// Whether a pixel colour string is in the `#rrggbbaa` form the sprite editor emits.
/proc/custom_accessory_valid_pixel(colour)
	return istext(colour) && length(colour) == 9 && findtext(colour, GLOB.custom_accessory_pixel_regex) == 1

/// State-name styles a document can bake.
#define CUSTOM_ACCESSORY_NAMING_MUTANT "mutant"
#define CUSTOM_ACCESSORY_NAMING_FLAT "flat"
/// Player-drawn bodypart art: one state per gender (`[body_zone]_m`), no layers and no colour
/// slots, because `get_limb_icon()` draws a bodypart as a single image tinted as a whole by
/// `draw_color`. See `build_state_name()`.
#define CUSTOM_ACCESSORY_NAMING_BODYPART "bodypart"

/// Player-drawn body markings: the same state plan as a bodypart (`[zone]_m` / `[zone]_f`, one
/// artwork per direction, tinted as a whole), because a marking is also drawn as a single image.
/// What differs is where the colour comes from - a marking carries its own colour and emissive from
/// `preferences.body_markings`, so its art is authored in luminance and multiplied by that, not by
/// the limb's `draw_color`.
#define CUSTOM_ACCESSORY_NAMING_MARKING "marking"

/// Prefix of every per-zone body-marking feature key ("body_marking_head", ...).
#define CUSTOM_ACCESSORY_MARKING_PREFIX "body_marking_"

/// Whether a feature key belongs to the body-marking system.
/proc/custom_accessory_is_marking_feature(feature_key)
	return istext(feature_key) && findtext(feature_key, CUSTOM_ACCESSORY_MARKING_PREFIX) == 1

/// Prefix of every per-zone bodypart pseudo-feature key ("bodypart_head", "bodypart_l_arm", ...).
#define CUSTOM_ACCESSORY_BODYPART_PREFIX "bodypart_"

/// Whether a feature key belongs to the Bodypart Appearance system rather than a mutant part.
/// Kept as a string test because those features deliberately live outside
/// `SSaccessories.sprite_accessories` (see modular_zzmeta/modules/bodypart_appearance).
/proc/custom_accessory_is_bodypart_feature(feature_key)

	return istext(feature_key) && findtext(feature_key, CUSTOM_ACCESSORY_BODYPART_PREFIX) == 1

/// Every state-naming style a document may declare. Listed in one place so adding a style cannot
/// leave a load/validate path quietly mapping it back to `mutant`.
/proc/custom_accessory_known_state_namings()
	return list(CUSTOM_ACCESSORY_NAMING_MUTANT, CUSTOM_ACCESSORY_NAMING_FLAT, CUSTOM_ACCESSORY_NAMING_BODYPART, CUSTOM_ACCESSORY_NAMING_MARKING)

/// The body zone a bodypart feature key addresses (`bodypart_l_arm` -> `l_arm`), or null.
///
/// Distinct from `bodypart_appearance_zone_from_dna_key()`: these are two different strings and
/// confusing them yields a variant with no zone, which bakes unreachable state names.
/proc/custom_accessory_bodypart_zone_from_feature(feature_key)
	if(!custom_accessory_is_bodypart_feature(feature_key))
		return null
	return copytext(feature_key, length(CUSTOM_ACCESSORY_BODYPART_PREFIX) + 1)

/// State suffixes are plain tokens: lowercase letters, digits and underscores, so they can be
/// concatenated into an icon_state without changing how it parses.
/proc/custom_accessory_is_state_suffix(value)
	if(!istext(value) || !length(value) || length(value) > 32)
		return FALSE
	for(var/index in 1 to length(value))
		if(!findtext("abcdefghijklmnopqrstuvwxyz0123456789_", copytext(value, index, index + 1)))
			return FALSE
	return TRUE

/// Cached per feature: whether our state naming can actually address its stock art.
GLOBAL_LIST_EMPTY(custom_accessory_renderable_cache)

/**
 * Whether our state naming can address this feature's stock art at all.
 *
 * A custom variant bakes states named `[gender]_[key]_[icon_state]_[layer][_colour]`, mirroring
 * `build_icon_state_bubber()`. A few features do not work that way:
 *
 * - the genital family names its states from *runtime* values instead (`sprite_suffix` is built
 *   from size and arousal, e.g. `m_breasts_7_FRONT`, `m_vagina_1_FRONT`), so art authored once
 *   can never be requested;
 * - anus and womb carry no on-mob art of their own.
 *
 * Offering an editor for those produces a permanently empty canvas and a variant that never
 * renders, which is worse than not offering it. This asks the icon files directly rather than
 * keeping a list of names to forget about.
 */
/proc/custom_accessory_feature_is_renderable(feature_key)
	if(!istext(feature_key) || !length(feature_key))
		return FALSE
	if(!isnull(GLOB.custom_accessory_renderable_cache[feature_key]))
		return GLOB.custom_accessory_renderable_cache[feature_key]

	var/renderable = FALSE
	var/list/accessories = SSaccessories.sprite_accessories[feature_key]
	if(islist(accessories))
		for(var/name in accessories)
			var/datum/sprite_accessory/accessory = accessories[name]
			if(!istype(accessory) || !accessory.factual || isnull(accessory.icon))
				continue
			if(isnull(accessory.icon_state) || accessory.icon_state == SPRITE_ACCESSORY_NONE)
				continue
			var/list/states = icon_states(new /icon(accessory.icon))
			if(!islist(states))
				continue
			var/list/layers = islist(accessory.relevent_layers) ? accessory.relevent_layers : list(EXTERNAL_ADJACENT)
			for(var/layer in layers)
				var/stem = "m_[accessory.key || feature_key]_[accessory.icon_state]_[layer]"
				for(var/candidate in list(stem, "[stem]_primary", "[stem]_secondary", "[stem]_tertiary"))
					if(candidate in states)
						renderable = TRUE
						break
				if(renderable)
					break
			if(renderable)
				break

	GLOB.custom_accessory_renderable_cache[feature_key] = renderable
	return renderable

/// Cached per feature: which colour spaces its stock accessories actually use.
GLOBAL_LIST_EMPTY(custom_accessory_color_space_cache)

/**
 * Which colour spaces a feature's own accessories use.
 *
 * Returns `list("tinted" = ..., "untinted" = ...)`. A custom variant is only allowed to switch
 * to a space its feature actually uses: offering "keep my own colours" for a part whose every
 * stock sprite is tinted would fight the colour system that part belongs to, and its colours
 * would stop following the character. Placeholder ("None") entries are ignored, since they say
 * nothing about how the feature is coloured.
 */
/proc/custom_accessory_feature_color_spaces(feature_key)
	. = list("tinted" = FALSE, "untinted" = FALSE)
	if(!istext(feature_key) || !length(feature_key))
		return .

	// A player-drawn bodypart is always tinted: `get_limb_icon()` multiplies the whole limb image by
	// the bodypart's own `draw_color` (skin tone or mutant colour), so its art is authored in
	// luminance like any other tinted part. Answering this before the stock-list walk also keeps
	// `clamp_color_space_to_feature()` from demoting the document to untinted.
	if(custom_accessory_is_bodypart_feature(feature_key))
		.["tinted"] = TRUE
		return .
	var/list/cached = GLOB.custom_accessory_color_space_cache[feature_key]
	if(islist(cached))
		return cached

	var/list/feature_list = SSaccessories.sprite_accessories[feature_key]
	if(!islist(feature_list) || !length(feature_list))
		return .

	for(var/name in feature_list)
		var/datum/sprite_accessory/accessory = feature_list[name]
		if(!istype(accessory) || !accessory.factual)
			continue
		if(accessory.color_src == USE_ONE_COLOR || accessory.color_src == USE_MATRIXED_COLORS)
			.["tinted"] = TRUE
		else
			.["untinted"] = TRUE

	GLOB.custom_accessory_color_space_cache[feature_key] = .
	return .

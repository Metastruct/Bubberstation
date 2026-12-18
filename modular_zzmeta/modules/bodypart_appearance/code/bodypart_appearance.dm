/**
 * Bodypart Appearance
 *
 * Per-zone, purely visual reskins of the wearer's own bodyparts. Head, chest, both arms and both
 * legs each pick which bodypart *type* they look like; the wearer's own species keeps governing
 * everything except the icon shown.
 *
 * This is the generalisation of the old Head Shape preference (modular_zzmeta/modules/head_shape),
 * which only ever handled the head and had three rough edges worth naming:
 *
 * - its default entry was "Headless", so simply enabling the feature hid the wearer's head;
 * - there was no entry to go back to the wearer's own head, so a chosen donor could only be undone
 *   by unticking the toggle;
 * - `limbs_and_markings` carried a head-only special case so its `reset_appearance()` pass would not
 *   wipe the reskin, because the preference loop runs *before* the middleware loop.
 *
 * All three are fixed here, and the third is now asked per zone instead of hardcoded.
 *
 * Purely visual, exactly like the feature it replaces: it reskins a bodypart through
 * `change_appearance()` (the same mechanism the IPC chassis skin uses), never touches
 * bodypart_overrides, never replaces organs, and deliberately never touches head_flags,
 * teeth_count, bodypart_traits or combat stats.
 *
 * The selection is stored in `dna.features["bodypart_appearance_<zone>"]` rather than in
 * `dna.mutant_bodyparts`, for two reasons: a bodypart typepath is not a sprite accessory (so it
 * must not reach `apply_customizable_dna_features_to_species()`, which filters mutant_bodyparts by
 * `factual` and forwards survivors to the species), and `dna.features` is already where the sibling
 * per-zone `limb_alpha_<zone>` values live and is copied by `/datum/dna/Copy()`.
 */

/// The entry that reverts a zone to the wearer's own bodypart. Always present in every zone.
#define BODYPART_APPEARANCE_NORMAL "Normal"

/// BODY_ZONE_* -> the feature key this zone reports to the custom-accessory library.
///
/// These are *not* mutant parts and are deliberately kept out of
/// `SSaccessories.sprite_accessories`: that list is walked by things that assume every entry is
/// a real accessory (the slime shapeshift menu offers every entry it can find, and
/// `assoc_to_keys_features()` silently drops `locked` entries, which would empty our dropdown).
/// The options themselves live in `GLOB.bodypart_appearance_options` instead.
GLOBAL_LIST_INIT(bodypart_appearance_zones, list(
	BODY_ZONE_HEAD = "bodypart_head",
	BODY_ZONE_CHEST = "bodypart_chest",
	BODY_ZONE_L_ARM = "bodypart_l_arm",
	BODY_ZONE_R_ARM = "bodypart_r_arm",
	BODY_ZONE_L_LEG = "bodypart_l_leg",
	BODY_ZONE_R_LEG = "bodypart_r_leg",
))

/// BODY_ZONE_* -> the toggle and the dropdown that carry that zone's preference.
///
/// Deliberately by type rather than by deriving a savefile key from the zone name: the head keeps
/// the legacy `head_shape_toggle` / `feature_head_shape` keys so characters keep the look they
/// already saved, and any lookup that assumed a `bodypart_<zone>_toggle` convention would silently
/// miss it.
GLOBAL_LIST_INIT(bodypart_appearance_toggle_types, list(
	BODY_ZONE_HEAD = /datum/preference/toggle/bodypart_appearance/head,
	BODY_ZONE_CHEST = /datum/preference/toggle/bodypart_appearance/chest,
	BODY_ZONE_L_ARM = /datum/preference/toggle/bodypart_appearance/l_arm,
	BODY_ZONE_R_ARM = /datum/preference/toggle/bodypart_appearance/r_arm,
	BODY_ZONE_L_LEG = /datum/preference/toggle/bodypart_appearance/l_leg,
	BODY_ZONE_R_LEG = /datum/preference/toggle/bodypart_appearance/r_leg,
))

GLOBAL_LIST_INIT(bodypart_appearance_choice_types, list(
	BODY_ZONE_HEAD = /datum/preference/choiced/bodypart_appearance/head,
	BODY_ZONE_CHEST = /datum/preference/choiced/bodypart_appearance/chest,
	BODY_ZONE_L_ARM = /datum/preference/choiced/bodypart_appearance/l_arm,
	BODY_ZONE_R_ARM = /datum/preference/choiced/bodypart_appearance/r_arm,
	BODY_ZONE_L_LEG = /datum/preference/choiced/bodypart_appearance/l_leg,
	BODY_ZONE_R_LEG = /datum/preference/choiced/bodypart_appearance/r_leg,
))

/// BODY_ZONE_* -> the name shown in the preferences menu.
GLOBAL_LIST_INIT(bodypart_appearance_zone_names, list(
	BODY_ZONE_HEAD = "Head Shape",
	BODY_ZONE_CHEST = "Torso Shape",
	BODY_ZONE_L_ARM = "Left Arm Shape",
	BODY_ZONE_R_ARM = "Right Arm Shape",
	BODY_ZONE_L_LEG = "Left Leg Shape",
	BODY_ZONE_R_LEG = "Right Leg Shape",
))

/// Zones that also offer a "hide this bodypart" entry, and what it is called there.
/// Only the head offers one: `limb_alpha` already exists as a per-zone slider, so hiding an arm or
/// a leg is a thing the player can do properly without us inventing a fake bodypart for it.
GLOBAL_LIST_INIT(bodypart_appearance_hidden_entries, list(
	BODY_ZONE_HEAD = "Headless",
))

/// BODY_ZONE_* -> (display name -> donor bodypart typepath).
///
/// A donor is never instantiated to reskin: its purely cosmetic icon vars are read through
/// `initial()` (see bodypart_appearance.dm's `get_donor_appearance()`), so the look matches what
/// the donor species actually renders. All paths are explicit rather than built from strings, so
/// the compiler catches a typo instead of silently producing a blank dropdown entry.
GLOBAL_LIST_INIT(bodypart_appearance_donors, list(
	BODY_ZONE_HEAD = list(
		"Lizard" = /obj/item/bodypart/head/lizard,
		"Moth" = /obj/item/bodypart/head/moth,
		"Snail" = /obj/item/bodypart/head/snail,
		"Jelly" = /obj/item/bodypart/head/jelly,
		"Podperson" = /obj/item/bodypart/head/pod,
		"Shadekin" = /obj/item/bodypart/head/shadekin,
		"Skrell" = /obj/item/bodypart/head/mutant/skrell,
		"Vox" = /obj/item/bodypart/head/mutant/vox,
		"Vox Primalis" = /obj/item/bodypart/head/mutant/vox_primalis,
		"Akula" = /obj/item/bodypart/head/mutant/akula,
		"Serpentid" = /obj/item/bodypart/head/mutant/serpentid,
		"Insect" = /obj/item/bodypart/head/mutant/insect,
		"Aquatic" = /obj/item/bodypart/head/mutant/aquatic,
		"Xenohybrid" = /obj/item/bodypart/head/mutant/xenohybrid,
		"Ghoul" = /obj/item/bodypart/head/mutant/ghoul,
		"Lycan" = /obj/item/bodypart/head/mutant/lycan,
		"Protean" = /obj/item/bodypart/head/mutant/protean,
		"Ethereal" = /obj/item/bodypart/head/ethereal,
		"Mushroom" = /obj/item/bodypart/head/mushroom,
		"Golem" = /obj/item/bodypart/head/golem,
		"Plasmaman" = /obj/item/bodypart/head/plasmaman,
		"Skeleton" = /obj/item/bodypart/head/skeleton,
	),
	BODY_ZONE_CHEST = list(
		"Lizard" = /obj/item/bodypart/chest/lizard,
		"Moth" = /obj/item/bodypart/chest/moth,
		"Teshari" = /obj/item/bodypart/chest/mutant/teshari,
		"Vox" = /obj/item/bodypart/chest/mutant/vox,
		"Vox Primalis" = /obj/item/bodypart/chest/mutant/vox_primalis,
		"Skrell" = /obj/item/bodypart/chest/mutant/skrell,
		"Akula" = /obj/item/bodypart/chest/mutant/akula,
		"Aquatic" = /obj/item/bodypart/chest/mutant/aquatic,
		"Insect" = /obj/item/bodypart/chest/mutant/insect,
		"Serpentid" = /obj/item/bodypart/chest/mutant/serpentid,
		"Xenohybrid" = /obj/item/bodypart/chest/mutant/xenohybrid,
		"Ghoul" = /obj/item/bodypart/chest/mutant/ghoul,
		"Lycan" = /obj/item/bodypart/chest/mutant/lycan,
		"Protean" = /obj/item/bodypart/chest/mutant/protean,
		"Tajaran" = /obj/item/bodypart/chest/mutant/tajaran,
		"Snail" = /obj/item/bodypart/chest/snail,
		"Jelly" = /obj/item/bodypart/chest/jelly,
		"Podperson" = /obj/item/bodypart/chest/pod,
		"Shadekin" = /obj/item/bodypart/chest/shadekin,
		"Ethereal" = /obj/item/bodypart/chest/ethereal,
		"Mushroom" = /obj/item/bodypart/chest/mushroom,
		"Golem" = /obj/item/bodypart/chest/golem,
		"Plasmaman" = /obj/item/bodypart/chest/plasmaman,
		"Skeleton" = /obj/item/bodypart/chest/skeleton,
	),
	BODY_ZONE_L_ARM = list(
		"Lizard" = /obj/item/bodypart/arm/left/lizard,
		"Moth" = /obj/item/bodypart/arm/left/moth,
		"Teshari" = /obj/item/bodypart/arm/left/mutant/teshari,
		"Vox" = /obj/item/bodypart/arm/left/mutant/vox,
		"Vox Primalis" = /obj/item/bodypart/arm/left/mutant/vox_primalis,
		"Skrell" = /obj/item/bodypart/arm/left/mutant/skrell,
		"Akula" = /obj/item/bodypart/arm/left/mutant/akula,
		"Aquatic" = /obj/item/bodypart/arm/left/mutant/aquatic,
		"Insect" = /obj/item/bodypart/arm/left/mutant/insect,
		"Serpentid" = /obj/item/bodypart/arm/left/mutant/serpentid,
		"Xenohybrid" = /obj/item/bodypart/arm/left/mutant/xenohybrid,
		"Ghoul" = /obj/item/bodypart/arm/left/mutant/ghoul,
		"Lycan" = /obj/item/bodypart/arm/left/mutant/lycan,
		"Protean" = /obj/item/bodypart/arm/left/mutant/protean,
		"Snail" = /obj/item/bodypart/arm/left/snail,
		"Jelly" = /obj/item/bodypart/arm/left/jelly,
		"Podperson" = /obj/item/bodypart/arm/left/pod,
		"Shadekin" = /obj/item/bodypart/arm/left/shadekin,
		"Ethereal" = /obj/item/bodypart/arm/left/ethereal,
		"Mushroom" = /obj/item/bodypart/arm/left/mushroom,
		"Golem" = /obj/item/bodypart/arm/left/golem,
		"Plasmaman" = /obj/item/bodypart/arm/left/plasmaman,
		"Skeleton" = /obj/item/bodypart/arm/left/skeleton,
	),
	BODY_ZONE_R_ARM = list(
		"Lizard" = /obj/item/bodypart/arm/right/lizard,
		"Moth" = /obj/item/bodypart/arm/right/moth,
		"Teshari" = /obj/item/bodypart/arm/right/mutant/teshari,
		"Vox" = /obj/item/bodypart/arm/right/mutant/vox,
		"Vox Primalis" = /obj/item/bodypart/arm/right/mutant/vox_primalis,
		"Skrell" = /obj/item/bodypart/arm/right/mutant/skrell,
		"Akula" = /obj/item/bodypart/arm/right/mutant/akula,
		"Aquatic" = /obj/item/bodypart/arm/right/mutant/aquatic,
		"Insect" = /obj/item/bodypart/arm/right/mutant/insect,
		"Serpentid" = /obj/item/bodypart/arm/right/mutant/serpentid,
		"Xenohybrid" = /obj/item/bodypart/arm/right/mutant/xenohybrid,
		"Ghoul" = /obj/item/bodypart/arm/right/mutant/ghoul,
		"Lycan" = /obj/item/bodypart/arm/right/mutant/lycan,
		"Protean" = /obj/item/bodypart/arm/right/mutant/protean,
		"Snail" = /obj/item/bodypart/arm/right/snail,
		"Jelly" = /obj/item/bodypart/arm/right/jelly,
		"Podperson" = /obj/item/bodypart/arm/right/pod,
		"Shadekin" = /obj/item/bodypart/arm/right/shadekin,
		"Ethereal" = /obj/item/bodypart/arm/right/ethereal,
		"Mushroom" = /obj/item/bodypart/arm/right/mushroom,
		"Golem" = /obj/item/bodypart/arm/right/golem,
		"Plasmaman" = /obj/item/bodypart/arm/right/plasmaman,
		"Skeleton" = /obj/item/bodypart/arm/right/skeleton,
	),
	BODY_ZONE_L_LEG = list(
		"Lizard" = /obj/item/bodypart/leg/left/lizard,
		"Moth" = /obj/item/bodypart/leg/left/moth,
		"Teshari" = /obj/item/bodypart/leg/left/mutant/teshari,
		"Vox" = /obj/item/bodypart/leg/left/mutant/vox,
		"Vox Primalis" = /obj/item/bodypart/leg/left/mutant/vox_primalis,
		"Skrell" = /obj/item/bodypart/leg/left/mutant/skrell,
		"Akula" = /obj/item/bodypart/leg/left/mutant/akula,
		"Aquatic" = /obj/item/bodypart/leg/left/mutant/aquatic,
		"Insect" = /obj/item/bodypart/leg/left/mutant/insect,
		"Serpentid" = /obj/item/bodypart/leg/left/mutant/serpentid,
		"Xenohybrid" = /obj/item/bodypart/leg/left/mutant/xenohybrid,
		"Ghoul" = /obj/item/bodypart/leg/left/mutant/ghoul,
		"Lycan" = /obj/item/bodypart/leg/left/mutant/lycan,
		"Protean" = /obj/item/bodypart/leg/left/mutant/protean,
		"Digitigrade" = /obj/item/bodypart/leg/left/digitigrade,
		"Digitigrade (Lizard)" = /obj/item/bodypart/leg/left/digitigrade/lizard,
		"Digitigrade (Teshari)" = /obj/item/bodypart/leg/left/digitigrade/teshari,
		"Digitigrade (Vox)" = /obj/item/bodypart/leg/left/digitigrade/vox,
		"Digitigrade (Xenohybrid)" = /obj/item/bodypart/leg/left/digitigrade/xenohybrid,
		"Digitigrade (Lycan)" = /obj/item/bodypart/leg/left/digitigrade/lycan,
		"Digitigrade (Shadekin)" = /obj/item/bodypart/leg/left/digitigrade/shadekin,
		"Snail" = /obj/item/bodypart/leg/left/snail,
		"Jelly" = /obj/item/bodypart/leg/left/jelly,
		"Podperson" = /obj/item/bodypart/leg/left/pod,
		"Shadekin" = /obj/item/bodypart/leg/left/shadekin,
		"Ethereal" = /obj/item/bodypart/leg/left/ethereal,
		"Mushroom" = /obj/item/bodypart/leg/left/mushroom,
		"Golem" = /obj/item/bodypart/leg/left/golem,
		"Plasmaman" = /obj/item/bodypart/leg/left/plasmaman,
		"Skeleton" = /obj/item/bodypart/leg/left/skeleton,
	),
	BODY_ZONE_R_LEG = list(
		"Lizard" = /obj/item/bodypart/leg/right/lizard,
		"Moth" = /obj/item/bodypart/leg/right/moth,
		"Teshari" = /obj/item/bodypart/leg/right/mutant/teshari,
		"Vox" = /obj/item/bodypart/leg/right/mutant/vox,
		"Vox Primalis" = /obj/item/bodypart/leg/right/mutant/vox_primalis,
		"Skrell" = /obj/item/bodypart/leg/right/mutant/skrell,
		"Akula" = /obj/item/bodypart/leg/right/mutant/akula,
		"Aquatic" = /obj/item/bodypart/leg/right/mutant/aquatic,
		"Insect" = /obj/item/bodypart/leg/right/mutant/insect,
		"Serpentid" = /obj/item/bodypart/leg/right/mutant/serpentid,
		"Xenohybrid" = /obj/item/bodypart/leg/right/mutant/xenohybrid,
		"Ghoul" = /obj/item/bodypart/leg/right/mutant/ghoul,
		"Lycan" = /obj/item/bodypart/leg/right/mutant/lycan,
		"Protean" = /obj/item/bodypart/leg/right/mutant/protean,
		"Digitigrade" = /obj/item/bodypart/leg/right/digitigrade,
		"Digitigrade (Lizard)" = /obj/item/bodypart/leg/right/digitigrade/lizard,
		"Digitigrade (Teshari)" = /obj/item/bodypart/leg/right/digitigrade/teshari,
		"Digitigrade (Vox)" = /obj/item/bodypart/leg/right/digitigrade/vox,
		"Digitigrade (Xenohybrid)" = /obj/item/bodypart/leg/right/digitigrade/xenohybrid,
		"Digitigrade (Lycan)" = /obj/item/bodypart/leg/right/digitigrade/lycan,
		"Digitigrade (Shadekin)" = /obj/item/bodypart/leg/right/digitigrade/shadekin,
		"Snail" = /obj/item/bodypart/leg/right/snail,
		"Jelly" = /obj/item/bodypart/leg/right/jelly,
		"Podperson" = /obj/item/bodypart/leg/right/pod,
		"Shadekin" = /obj/item/bodypart/leg/right/shadekin,
		"Ethereal" = /obj/item/bodypart/leg/right/ethereal,
		"Mushroom" = /obj/item/bodypart/leg/right/mushroom,
		"Golem" = /obj/item/bodypart/leg/right/golem,
		"Plasmaman" = /obj/item/bodypart/leg/right/plasmaman,
		"Skeleton" = /obj/item/bodypart/leg/right/skeleton,
	),
))

// ---------------------------------------------------------------------------
// Choice datum
// ---------------------------------------------------------------------------

/**
 * One selectable appearance for one zone.
 *
 * These are *not* mutant parts and never render through a bodypart overlay. They do not live in
 * `SSaccessories.sprite_accessories` either (see GLOB.bodypart_appearance_zones): they are only
 * ever read through `bodypart_appearance_options()`.
 */
/datum/sprite_accessory/bodypart
	/// Never tinted: the reskinned bodypart keeps its own skin tone / mutant colour, which
	/// `update_draw_color()` multiplies over whatever icon we borrowed.
	color_src = null
	/// BODY_ZONE_* this option reskins.
	var/body_zone = BODY_ZONE_HEAD
	/// Bodypart typepath whose cosmetic icon vars are borrowed via `initial()`. Null means "the
	/// wearer's own bodypart", i.e. the revert entry.
	var/obj/item/bodypart/donor_bodypart_type
	/// Hide the bodypart outright (alpha 0) instead of reskinning it. Head only, so far.
	var/hidden = FALSE

// ---------------------------------------------------------------------------
// Options
// ---------------------------------------------------------------------------

/**
 * Every zone's options, keyed by display name, built once on first use.
 *
 * Entries come from GLOB.bodypart_appearance_donors, so adding a donor later is one line of data
 * rather than a new subtype.
 *
 * Built lazily rather than at init for two reasons: `SSaccessories/PreInit` runs before global
 * lists are initialised (its own comment warns about exactly this), and the "Normal" entry has to
 * exist even for a zone whose data table is empty.
 */
GLOBAL_LIST_EMPTY(bodypart_appearance_options)

/proc/build_bodypart_appearance_options()
	for(var/body_zone in GLOB.bodypart_appearance_zones)
		var/list/entries = list()

		// The revert entry is always first and always present: a zone must never be a one-way trip.
		var/datum/sprite_accessory/bodypart/normal = new()
		normal.name = BODYPART_APPEARANCE_NORMAL
		normal.body_zone = body_zone
		entries[normal.name] = normal

		var/hidden_name = GLOB.bodypart_appearance_hidden_entries[body_zone]
		if(!isnull(hidden_name))
			var/datum/sprite_accessory/bodypart/appearance_hidden = new()
			appearance_hidden.name = hidden_name
			appearance_hidden.body_zone = body_zone
			appearance_hidden.hidden = TRUE
			entries[appearance_hidden.name] = appearance_hidden

		for(var/donor_name in GLOB.bodypart_appearance_donors[body_zone])
			var/datum/sprite_accessory/bodypart/donor = new()
			donor.name = donor_name
			donor.body_zone = body_zone
			donor.donor_bodypart_type = GLOB.bodypart_appearance_donors[body_zone][donor_name]
			entries[donor.name] = donor

		GLOB.bodypart_appearance_options[body_zone] = entries

/// This zone's options as an assoc list of display name -> datum, built on first use.
/proc/bodypart_appearance_options(body_zone)
	if(!islist(GLOB.bodypart_appearance_options[body_zone]))
		build_bodypart_appearance_options()
	return GLOB.bodypart_appearance_options[body_zone]

/**
 * Whether an augmentation currently replaces this zone on the wearer.
 *
 * Augments apply in the middleware loop, i.e. after the preference loop, and the setup-mode path
 * in `augment_item/limb/apply()` overwrites `limb_id`, `icon_static`/`icon_greyscale`,
 * `is_dimorphic` and `should_draw_greyscale` on the very same bodypart - so for any zone an
 * augment touches it wins, and a Bodypart Appearance selection for that zone would sit in the UI
 * doing nothing while still being saved. Both preferences are therefore hidden for the zone.
 *
 * The augment is the thing that should win: it is a costed, mechanical choice whose art carries
 * meaning (this limb is a prosthetic, or there is no limb at all), and letting a free cosmetic
 * selection paint over it would mask both the robotic-style picker and the "No Left Arm" option.
 */
/proc/bodypart_appearance_zone_is_augmented(datum/preferences/preferences, body_zone)
	if(isnull(preferences) || isnull(body_zone))
		return FALSE
	var/list/augments = preferences.augments
	if(!length(augments))
		return FALSE
	// Ask the middleware that owns the augment names rather than hardcoding a zone -> slot-name map
	// here, so renaming a slot there cannot silently desynchronise this check.
	for(var/datum/preference_middleware/middleware as anything in preferences.middleware)
		// A typed loop var does not filter in DM - it just assigns - so ask rather than assume, and
		// narrow to the owning type before touching a var only it declares.
		if(!istype(middleware, /datum/preference_middleware/limbs_and_markings))
			continue
		var/datum/preference_middleware/limbs_and_markings/limb_middleware = middleware
		var/slot_name = limb_middleware.limbs_to_process[body_zone]
		if(isnull(slot_name))
			continue
		return !isnull(augments[slot_name])
	return FALSE

// ---------------------------------------------------------------------------
// Preferences
// ---------------------------------------------------------------------------

/**
 * Whether the wearer of these preferences may use Bodypart Appearance at all.
 *
 * This is the single gate for the whole feature, on purpose: it is deliberately one proc rather
 * than a check repeated in six preference types, so changing how it is gated (for example making
 * it available without "Allow Mismatched Parts") is one edit.
 */
/datum/preference/proc/bodypart_appearance_is_available(datum/preferences/preferences)
	if(isnull(preferences))
		return FALSE
	if(!preferences.read_preference(/datum/preference/toggle/allow_mismatched_parts))
		return FALSE
	return !bodypart_appearance_wearer_is_restricted(preferences)

/**
 * Species whose own body is irregular enough that borrowing another bodypart's look is not
 * fixable by the per-zone position corrections we have.
 *
 * Teshari's head needs a direction-aware scale/shift transform (a uniform `.transform` would also
 * stretch East/West, which are already the right width), and Serpentid's head is offset in a way
 * that only `serpentid_head_position_fix` in `get_limb_icon()` can compensate for - and only when
 * it is the head being borrowed onto a normal body. Rather than offer an option that renders
 * subtly wrong for these two, they are excluded, exactly as the feature this replaces did.
 */
/datum/preference/proc/bodypart_appearance_wearer_is_restricted(datum/preferences/preferences)
	var/species_type = preferences.read_preference(/datum/preference/choiced/species)
	return ispath(species_type, /datum/species/teshari) || ispath(species_type, /datum/species/gas)

/// Feature key holding `body_zone`'s options.
/proc/bodypart_appearance_feature_key(body_zone)
	return GLOB.bodypart_appearance_zones[body_zone]

/// The zone a **DNA** key like `bodypart_appearance_head` belongs to, or null.
///
/// Note this parses the DNA key, not the feature key (`bodypart_head`) - passing the feature key
/// here returns null, which silently produced a variant with no zone (and therefore no baked
/// state names). Use `custom_accessory_bodypart_zone_from_feature()` for feature keys.
/proc/bodypart_appearance_zone_from_dna_key(key)
	if(!istext(key) || !length(key))
		return null
	var/prefix = "bodypart_appearance_"
	if(findtext(key, prefix) != 1)
		return null
	return copytext(key, length(prefix) + 1)

/**
 * Whether this zone currently has a non-default appearance selected.
 *
 * Used by `limbs_and_markings` so its `reset_appearance()` pass leaves a reskinned zone alone. It
 * is asked per zone rather than special-casing the head, which is what the old Head Shape
 * preference did and what would otherwise silently wipe arms and legs.
 */
/proc/bodypart_appearance_is_enabled(datum/preferences/preferences, body_zone)
	if(isnull(preferences))
		return FALSE
	var/toggle_type = GLOB.bodypart_appearance_toggle_types[body_zone]
	if(isnull(toggle_type))
		return FALSE
	return !!preferences.read_preference(toggle_type)

/// The per-zone toggle that reveals a zone's dropdown.
/datum/preference/toggle/bodypart_appearance
	abstract_type = /datum/preference/toggle/bodypart_appearance
	category = PREFERENCE_CATEGORY_SECONDARY_FEATURES
	savefile_identifier = PREFERENCE_CHARACTER
	default_value = FALSE
	can_randomize = FALSE
	/// BODY_ZONE_* this toggle covers.
	var/limb_zone

/datum/preference/toggle/bodypart_appearance/is_accessible(datum/preferences/preferences)
	if(!..())
		return FALSE
	return bodypart_appearance_is_available(preferences) && !bodypart_appearance_zone_is_augmented(preferences, limb_zone)

/datum/preference/toggle/bodypart_appearance/apply_to_human(mob/living/carbon/human/target, value, datum/preferences/preferences)
	// Nothing to write: the selection itself is applied by the choiced preference alongside this
	// one, which knows whether the player has the zone enabled.
	return TRUE

/// The per-zone dropdown.
/datum/preference/choiced/bodypart_appearance
	abstract_type = /datum/preference/choiced/bodypart_appearance
	category = PREFERENCE_CATEGORY_SECONDARY_FEATURES
	savefile_identifier = PREFERENCE_CHARACTER
	can_randomize = FALSE
	// Must run after the species preference, which is what rebuilds bodyparts from scratch: a
	// reskin applied before that lands on an object about to be discarded. It must also run after
	// the `limb_alpha_<zone>` preference (PRIORITY_DEFAULT), which writes the same DNA key this
	// does when a zone is hidden - at the default priority this ran first and the slider then
	// overwrote the hidden alpha back to opaque.
	priority = PREFERENCE_PRIORITY_BODYPARTS
	/// BODY_ZONE_* this dropdown covers.
	var/limb_zone

/datum/preference/choiced/bodypart_appearance/init_possible_values()
	return assoc_to_keys_features(bodypart_appearance_options(limb_zone))

/datum/preference/choiced/bodypart_appearance/create_default_value()
	return BODYPART_APPEARANCE_NORMAL

// ---------------------------------------------------------------------------
// Player-drawn bodyparts (increment 6b)
// ---------------------------------------------------------------------------
//
// Bodypart Appearance is a preference hierarchy of its own, so it tells the custom-accessory
// machinery how to treat it through the same four hooks any hierarchy uses. The art is not stock
// sprite-accessory art, so its "stock list" is this module's own option table and its seeding goes
// through `seed_bodypart()` rather than `seed_from_stock()`.

/datum/preference/choiced/bodypart_appearance/get_custom_feature_key()
	return bodypart_appearance_feature_key(limb_zone)

/// The seedable options for this zone. `create_variant()` reads its seed out of this list, so it has
/// to be the same datum objects the dropdown is built from - not a copy.
/datum/preference/choiced/bodypart_appearance/get_custom_stock_list()
	return bodypart_appearance_options(limb_zone)

/datum/preference/choiced/bodypart_appearance/get_custom_feature_display_name()
	return GLOB.bodypart_appearance_zone_names[limb_zone] || ..()

/// Accept one of the player's own `custom:<key>` markers, exactly as the mutant-part preferences do.
/// Without this the saved marker would be sanitised back to "Normal" on every load.
/datum/preference/choiced/bodypart_appearance/deserialize(input, datum/preferences/preferences)
	return custom_accessory_deserialize_choice(src, input, preferences)

/datum/preference/choiced/bodypart_appearance/is_valid(value, datum/preferences/preferences)
	if(is_custom_accessory_name(value))
		return custom_accessory_is_owned(preferences, get_custom_feature_key(), value)
	return ..()

/datum/preference/choiced/bodypart_appearance/is_accessible(datum/preferences/preferences)
	if(!..())
		return FALSE
	// Hidden when the zone's toggle is off, and equally when an augmentation replaces this limb.
	// The augmented check is repeated here rather than relying on the toggle: the toggle can be
	// inaccessible while its stored value is still TRUE, which would otherwise leave a dropdown
	// with no toggle above it and no effect.
	return bodypart_appearance_is_enabled(preferences, limb_zone) && !bodypart_appearance_zone_is_augmented(preferences, limb_zone)

/datum/preference/choiced/bodypart_appearance/apply_to_human(mob/living/carbon/human/target, value, datum/preferences/preferences)
	if(!istype(target) || isnull(target.dna))
		return FALSE
	// Toggle off: leave the bodypart exactly as species application set it up moments ago in this
	// same pass. Nothing to undo, since `regenerate_organs()` rebuilds bodyparts from scratch on
	// every apply - which is also why the stored value is still written below.
	var/enabled = bodypart_appearance_is_enabled(preferences, limb_zone)
	var/selection = enabled ? value : BODYPART_APPEARANCE_NORMAL
	if(!istext(selection) || !length(selection))
		selection = BODYPART_APPEARANCE_NORMAL
	target.dna.features["bodypart_appearance_[limb_zone]"] = selection
	if(!enabled)
		return FALSE
	return bodypart_appearance_apply(target, limb_zone, selection, preferences)

// The head keeps the old Head Shape savefile keys so characters keep the look they already saved.
// New zones use a consistent `bodypart_<zone>` naming.
/datum/preference/toggle/bodypart_appearance/head
	savefile_key = "head_shape_toggle"
	limb_zone = BODY_ZONE_HEAD

/datum/preference/choiced/bodypart_appearance/head
	savefile_key = "feature_head_shape"
	limb_zone = BODY_ZONE_HEAD

/datum/preference/toggle/bodypart_appearance/chest
	savefile_key = "bodypart_chest_toggle"
	limb_zone = BODY_ZONE_CHEST

/datum/preference/choiced/bodypart_appearance/chest
	savefile_key = "feature_bodypart_chest"
	limb_zone = BODY_ZONE_CHEST

/datum/preference/toggle/bodypart_appearance/l_arm
	savefile_key = "bodypart_l_arm_toggle"
	limb_zone = BODY_ZONE_L_ARM

/datum/preference/choiced/bodypart_appearance/l_arm
	savefile_key = "feature_bodypart_l_arm"
	limb_zone = BODY_ZONE_L_ARM

/datum/preference/toggle/bodypart_appearance/r_arm
	savefile_key = "bodypart_r_arm_toggle"
	limb_zone = BODY_ZONE_R_ARM

/datum/preference/choiced/bodypart_appearance/r_arm
	savefile_key = "feature_bodypart_r_arm"
	limb_zone = BODY_ZONE_R_ARM

/datum/preference/toggle/bodypart_appearance/l_leg
	savefile_key = "bodypart_l_leg_toggle"
	limb_zone = BODY_ZONE_L_LEG

/datum/preference/choiced/bodypart_appearance/l_leg
	savefile_key = "feature_bodypart_l_leg"
	limb_zone = BODY_ZONE_L_LEG

/datum/preference/toggle/bodypart_appearance/r_leg
	savefile_key = "bodypart_r_leg_toggle"
	limb_zone = BODY_ZONE_R_LEG

/datum/preference/choiced/bodypart_appearance/r_leg
	savefile_key = "feature_bodypart_r_leg"
	limb_zone = BODY_ZONE_R_LEG

// ---------------------------------------------------------------------------
// Applying
// ---------------------------------------------------------------------------

/**
 * Reskin one of `target`'s bodyparts to `selection`.
 *
 * Returns TRUE when the bodypart was actually touched. Every failure path returns FALSE and leaves
 * the species' own bodypart in place: a missing zone (dismembered, prosthetic, stumped) or an
 * unknown entry is not worth a runtime, and the feature is cosmetic.
 */
/proc/bodypart_appearance_apply(mob/living/carbon/human/target, body_zone, selection, datum/preferences/preferences)
	if(!istype(target) || !istext(body_zone) || !istext(selection))
		return FALSE
	// An augmentation owns this limb: it applies after us and overwrites the look anyway, and
	// touching it first can only produce a half-applied intermediate state. Leave it alone.
	if(bodypart_appearance_zone_is_augmented(preferences, body_zone))
		return FALSE
	var/list/entries = bodypart_appearance_options(body_zone)
	if(!islist(entries))
		return FALSE
	var/datum/sprite_accessory/bodypart/choice = entries[selection]
	if(!istype(choice))
		return FALSE
	var/obj/item/bodypart/part = target.get_bodypart(body_zone)
	if(isnull(part))
		return FALSE

	// `limb_alpha` is read by `update_limb()` for every zone, so hiding a bodypart and un-hiding it
	// are the same write. Restoring from the player's own slider value rather than a hardcoded 255
	// is what stops a deliberately transparent limb being made opaque by an unrelated change.
	var/hidden_alpha = 0
	var/normal_alpha = bodypart_appearance_restore_alpha(preferences, body_zone)
	if(choice.hidden)
		target.dna.features["limb_alpha_[body_zone]"] = hidden_alpha
		return TRUE
	target.dna.features["limb_alpha_[body_zone]"] = normal_alpha

	if(isnull(choice.donor_bodypart_type))
		// "Normal": put the species' own look back. Bodyparts are rebuilt every apply, so this is
		// normally already a no-op - it matters when a bodypart survived an apply unchanged.
		part.reset_appearance()
		return TRUE

	var/list/appearance = part.get_donor_appearance(choice.donor_bodypart_type)
	part.change_appearance(
		appearance["icon"],
		appearance["limb_id"],
		appearance["greyscale"],
		appearance["dimorphic"],
	)
	// Only the head carries per-feature worn offsets (hats, masks, glasses, ears); other zones have
	// nothing to reposition.
	if(body_zone == BODY_ZONE_HEAD)
		// `part` is typed as the base bodypart, so the head-only proc needs the narrower type.
		var/obj/item/bodypart/head/head_part = part
		if(istype(head_part))
			head_part.apply_donor_head_offsets(choice.donor_bodypart_type)
	return TRUE

/// The zone's own `limb_alpha` preference value, mirroring how that preference applies itself.
/proc/bodypart_appearance_restore_alpha(datum/preferences/preferences, body_zone)
	var/datum/preference/numeric/limb_alpha/alpha_preference = GLOB.preference_entries_by_key["limb_alpha_[body_zone]"]
	if(isnull(alpha_preference))
		return 255
	if(isnull(preferences))
		return alpha_preference.create_default_value()
	if(!preferences.read_preference(/datum/preference/toggle/limb_alpha_per_limb))
		return alpha_preference.create_default_value()
	var/value = preferences.read_preference(alpha_preference.type)
	return isnum(value) ? value : alpha_preference.create_default_value()

// ---------------------------------------------------------------------------
// Donor look
// ---------------------------------------------------------------------------

/**
 * Read the purely-cosmetic icon vars off another bodypart TYPE (never instantiated) via
 * `initial()`, mirroring `get_limb_icon()`'s own `used_icon` selection so the borrowed look renders
 * exactly like it does on the donor species.
 *
 * Lives on `/obj/item/bodypart` (not in the preference) because `icon_static`/`icon_greyscale` are
 * VAR_PROTECTED.
 */
/obj/item/bodypart/proc/get_donor_appearance(obj/item/bodypart/donor_type)
	var/effective_greyscale = !!(initial(donor_type.should_draw_greyscale) && initial(donor_type.icon_greyscale))
	return list(
		"icon" = effective_greyscale ? initial(donor_type.icon_greyscale) : initial(donor_type.icon_static),
		"greyscale" = effective_greyscale,
		"limb_id" = initial(donor_type.limb_id),
		"dimorphic" = initial(donor_type.is_dimorphic),
	)

/**
 * Some species heads (Teshari, notably) are an unusual size/shape and carry `worn_feature_offset`
 * datums (see code/modules/surgery/bodyparts/worn_feature_offset.dm) that reposition hats/masks/
 * glasses/ears/face overlays to fit. Those offsets only ever get set at runtime inside the donor
 * type's own `Initialize()`, never as a static `initial()` value, so the only way to read them is to
 * briefly instantiate the donor type, copy whatever offsets it actually ended up with, and clean up.
 *
 * Also explicitly clears our own offsets for keys the donor doesn't set, so a species with its own
 * special offsets does not keep them under a borrowed head.
 */
/obj/item/bodypart/head/proc/apply_donor_head_offsets(obj/item/bodypart/head/donor_type)
	var/obj/item/bodypart/head/temp_donor = new donor_type()
	for(var/feature_key in list(OFFSET_EARS, OFFSET_GLASSES, OFFSET_FACEMASK, OFFSET_HEAD, OFFSET_FACE))
		var/datum/worn_feature_offset/existing_offset = feature_offsets[feature_key]
		if(existing_offset)
			qdel(existing_offset)
		var/datum/worn_feature_offset/donor_offset = temp_donor.feature_offsets[feature_key]
		if(donor_offset)
			new /datum/worn_feature_offset(src, feature_key, donor_offset.offset_x, donor_offset.offset_y)
	qdel(temp_donor)

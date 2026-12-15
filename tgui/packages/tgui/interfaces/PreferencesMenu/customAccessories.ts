// THIS IS A METATSTRUCT (modular_zzmeta) UI FILE
import type {
  SpriteData,
  SpriteEditorColorMode,
} from '../common/SpriteEditor/Types/types';

/** One player-authored variant, as listed under its feature. */
export type CustomAccessoryVariant = {
  key: string;
  name: string;
  /** Stock accessory this was seeded from, for "duplicate". */
  seed?: string | null;
  updatedAt?: number;
};

/** One customisable feature (ears, horns, tail, ...). */
export type CustomAccessoryFeature = {
  key: string;
  name: string;
  /** Current preference value: a stock name, or a `custom:<key>` marker. */
  current: string;
  /**
   * Stock accessory "Create" would seed from, or null when the current selection is
   * unusable (e.g. "None") or already custom.
   */
  seed?: string | null;
  /** The preference's savefile key, used to select a variant. */
  preferenceKey: string;
  /** Savefile key of the tri-colour preference carrying this part's tints, if any. */
  colourPreferenceKey?: string | null;
  variants: CustomAccessoryVariant[];
};

export type CustomAccessoryLimits = {
  maxCanvas: number;
  maxVariants: number;
};

/**
 * An open editor session. Mirrors what `sprite_editor_workspace.sprite_editor_ui_data()`
 * returns, plus the variant's identity and the tints the game will multiply by.
 */
export type CustomAccessoryEditorData = {
  colorMode: SpriteEditorColorMode;
  toolFlags?: number;
  undoStack: string[];
  redoStack: string[];
  sprite: SpriteData;
  key: string;
  name: string;
  feature: string;
  /** TRUE when the art is authored in luminance and tinted by the game. */
  greyscale: boolean;
  /**
   * Whether this part may switch colour space at all. The feature decides: a mode is only
   * offered when its stock accessories use it.
   */
  canToggleColorSpace: boolean;
  /** Savefile key of the tri-colour preference, for editing the tints inline. */
  colourPreferenceKey?: string | null;
  /** The tints the game will multiply this part by, in colour-slot order. */
  tints: CustomAccessoryTint[];
  /** How many of the feature's colours this variant uses (1-3, or 0 when untinted). */
  colourSlots: number;
  /** Whether this part addresses its art per colour slot, and so can change the count. */
  canChangeColourSlots: boolean;
  /** Upper bound for `colourSlots`. */
  maxColourSlots: number;
  /** Smallest and largest canvas edge the server accepts. */
  canvasMin: number;
  canvasMax: number;
  /** Animation: which frame is being authored (1-based), and how many the variant has. */
  frame: number;
  frameCount: number;
  /** Per-frame hold in DMI tenths of a second, one entry per frame. */
  frameDelays: number[];
  /** Server-side caps on frames and per-frame delay. */
  maxFrames: number;
  maxFrameDelay: number;
  /** Repeat count for a multi-frame state; 0 means "no loop hint". */
  loopCount: number;
  /** Ping-pong: play the frames forward then back. */
  rewind: boolean;
};

export type CustomAccessoryTint = {
  /** Colour slot suffix: "primary", "secondary", "tertiary". */
  slot: string;
  /** Tri-colour index as a string ("1".."3"), for the prefs colour picker action. */
  index: string;
  colour: string;
};

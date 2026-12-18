// THIS IS A META UI FILE
// Bodypart Appearance: one toggle + one dropdown per body zone, replacing the old head-only
// Head Shape feature (modular_zzmeta/modules/bodypart_appearance).
import {
  CheckboxInput,
  type Feature,
  type FeatureChoicedServerData,
  type FeatureToggle,
  type FeatureValueProps,
} from '../base';
import { FeatureDropdownInput } from '../dropdowns';

/// The head keeps the old `head_shape` ids so characters keep the look they already saved; the
/// other five zones use `bodypart_<zone>`. Both match the DM savefile keys exactly.
const dropdown = (
  props: FeatureValueProps<string, string, FeatureChoicedServerData>,
) => <FeatureDropdownInput buttons {...props} />;

const RESKIN_NOTE =
  'Purely cosmetic: your own species still governs everything but the icon shown, and your colours, hair and markings apply normally.';

export const head_shape_toggle: FeatureToggle = {
  name: 'Head Shape',
  description: 'Requires "Allow Mismatched Parts".',
  component: CheckboxInput,
};

export const feature_head_shape: Feature<string> = {
  name: 'Head Shape Selection',
  description: `${RESKIN_NOTE} "Headless" hides the head entirely; "Normal" uses your species' own head.`,
  component: dropdown,
};

export const bodypart_chest_toggle: FeatureToggle = {
  name: 'Torso Shape',
  description: 'Requires "Allow Mismatched Parts".',
  component: CheckboxInput,
};

export const feature_bodypart_chest: Feature<string> = {
  name: 'Torso Shape Selection',
  description: RESKIN_NOTE,
  component: dropdown,
};

export const bodypart_l_arm_toggle: FeatureToggle = {
  name: 'Left Arm Shape',
  description: 'Requires "Allow Mismatched Parts".',
  component: CheckboxInput,
};

export const feature_bodypart_l_arm: Feature<string> = {
  name: 'Left Arm Shape Selection',
  description: RESKIN_NOTE,
  component: dropdown,
};

export const bodypart_r_arm_toggle: FeatureToggle = {
  name: 'Right Arm Shape',
  description: 'Requires "Allow Mismatched Parts".',
  component: CheckboxInput,
};

export const feature_bodypart_r_arm: Feature<string> = {
  name: 'Right Arm Shape Selection',
  description: RESKIN_NOTE,
  component: dropdown,
};

export const bodypart_l_leg_toggle: FeatureToggle = {
  name: 'Left Leg Shape',
  description: 'Requires "Allow Mismatched Parts".',
  component: CheckboxInput,
};

export const feature_bodypart_l_leg: Feature<string> = {
  name: 'Left Leg Shape Selection',
  description: RESKIN_NOTE,
  component: dropdown,
};

export const bodypart_r_leg_toggle: FeatureToggle = {
  name: 'Right Leg Shape',
  description: 'Requires "Allow Mismatched Parts".',
  component: CheckboxInput,
};

export const feature_bodypart_r_leg: Feature<string> = {
  name: 'Right Leg Shape Selection',
  description: RESKIN_NOTE,
  component: dropdown,
};
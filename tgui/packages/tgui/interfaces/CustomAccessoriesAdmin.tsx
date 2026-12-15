// THIS IS A METATSTRUCT (modular_zzmeta) UI FILE
//
// Admin view of every player-authored sprite variant. Wipe-only: there is no disable/hide state,
// so the only destructive action is deletion, and it asks first.
import { useState } from 'react';
import { useBackend } from 'tgui/backend';
import { Box, Button, NoticeBox, Section, Stack } from 'tgui-core/components';

import { Window } from '../layouts';

type Variant = {
  key: string;
  name: string;
  feature: string;
  seededFrom?: string | null;
  updatedAt?: number;
  contentHash?: string | null;
};

type Owner = {
  ckey: string;
  count: number;
  sortKey: number;
  variants: Variant[];
};

type Data = {
  owners: Owner[];
  limits: { maxCanvas: number; maxVariants: number };
};

/** One destructive action awaiting confirmation: `type:ckey[:key]`. */
type Pending = string | null;

const stamp = (value?: number) => {
  if (!value) {
    return 'unknown';
  }
  // Server sends world.realtime (deciseconds since reboot is not comparable across rounds),
  // so only render it as "stamp N" rather than pretending it is a date.
  return `stamp ${Math.round(value)}`;
};

export const CustomAccessoriesAdmin = () => {
  const { act, data } = useBackend<Data>();
  const owners = data.owners ?? [];
  const [pending, setPending] = useState<Pending>(null);
  const [expanded, setExpanded] = useState<string | null>(null);

  /** Ask once, act on the second click. No floating modal: they fight the BYOND canvas. */
  const confirmThen = (token: string, run: () => void) => {
    if (pending !== token) {
      setPending(token);
      return;
    }
    setPending(null);
    run();
  };

  const totalVariants = owners.reduce((sum, owner) => sum + owner.count, 0);

  return (
    <Window title="Custom Sprites Manager" width={720} height={620}>
      <Window.Content scrollable>
        <Section
          title="Custom Sprites"
          buttons={
            <Button
              icon="sync"
              tooltip="Reload from disk"
              onClick={() => {
                setPending(null);
                act('refresh');
              }}
            >
              Refresh
            </Button>
          }
        >
          <Box color="label">
            {owners.length} owner{owners.length === 1 ? '' : 's'},{' '}
            {totalVariants} variant{totalVariants === 1 ? '' : 's'}. Serving{' '}
            {data.limits?.maxVariants} variants per player at up to{' '}
            {data.limits?.maxCanvas}x{data.limits?.maxCanvas} canvas.
          </Box>
          {!!pending && (
            <NoticeBox danger mt={1}>
              Click the highlighted button again to confirm. Wiping is permanent
              and reverts affected characters to the stock part.
            </NoticeBox>
          )}
        </Section>

        {!owners.length && (
          <Section>
            <Box color="label">No player has authored a sprite variant.</Box>
          </Section>
        )}
        {owners.map((owner) => (
          <Section
            key={owner.ckey}
            title={`${owner.ckey} - ${owner.count} variant${owner.count === 1 ? '' : 's'}`}
            buttons={
              <Stack>
                <Stack.Item>
                  <Button
                    color={
                      pending === `garbage:${owner.ckey}` ? 'bad' : undefined
                    }
                    icon="broom"
                    tooltip="Delete variant files that no index refers to"
                    onClick={() =>
                      confirmThen(`garbage:${owner.ckey}`, () =>
                        act('collect_garbage', { ckey: owner.ckey }),
                      )
                    }
                  >
                    Clean orphans
                  </Button>
                </Stack.Item>
                <Stack.Item>
                  <Button
                    color={
                      pending === `owner:${owner.ckey}` ? 'bad' : undefined
                    }
                    icon="trash"
                    tooltip="Wipe every variant this player owns"
                    onClick={() =>
                      confirmThen(`owner:${owner.ckey}`, () =>
                        act('wipe_owner', { ckey: owner.ckey }),
                      )
                    }
                  >
                    Wipe all
                  </Button>
                </Stack.Item>
                <Stack.Item>
                  <Button
                    icon={expanded === owner.ckey ? 'compress' : 'expand'}
                    onClick={() =>
                      setExpanded(expanded === owner.ckey ? null : owner.ckey)
                    }
                  >
                    {expanded === owner.ckey ? 'Collapse' : 'Expand'}
                  </Button>
                </Stack.Item>
              </Stack>
            }
          >
            {expanded === owner.ckey && (
              <Stack vertical>
                {owner.variants.map((variant) => {
                  const token = `variant:${owner.ckey}:${variant.key}`;
                  return (
                    <Stack.Item key={variant.key}>
                      <Stack align="center">
                        <Stack.Item grow>
                          <Box bold>{variant.name}</Box>
                          <Box color="label" fontSize="11px">
                            {variant.feature}
                            {variant.seededFrom
                              ? ` - seeded from "${variant.seededFrom}"`
                              : ' - blank'}
                            {` - ${stamp(variant.updatedAt)}`}
                          </Box>
                        </Stack.Item>
                        <Stack.Item>
                          <Box color="label" fontSize="11px">
                            {variant.key}
                          </Box>
                        </Stack.Item>
                        <Stack.Item>
                          <Button
                            color={pending === token ? 'bad' : undefined}
                            icon="trash"
                            onClick={() =>
                              confirmThen(token, () =>
                                act('wipe', {
                                  ckey: owner.ckey,
                                  key: variant.key,
                                }),
                              )
                            }
                          >
                            Wipe
                          </Button>
                        </Stack.Item>
                      </Stack>
                    </Stack.Item>
                  );
                })}
              </Stack>
            )}
          </Section>
        ))}
      </Window.Content>
    </Window>
  );
};

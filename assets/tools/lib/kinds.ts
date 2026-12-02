export type Kind = "hammy" | "creature" | "planet" | "background";

export const KINDS: Record<
  Kind,
  { width: number; height: number; transparent: boolean }
> = {
  hammy: { width: 1024, height: 1536, transparent: true },
  creature: { width: 1024, height: 1024, transparent: true },
  planet: { width: 1024, height: 1024, transparent: true },
  background: { width: 1184, height: 2560, transparent: false },
};
export const NAME_RE = /^[a-z][a-z0-9-]*$/;
export const MAX_BYTES = 8388608;
export const MAX_EDGE = 3840;
export const MIN_COVERAGE = 0.05;
export const MAX_COVERAGE = 0.95;

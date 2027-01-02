import type { Schemas } from "@/lib/api";
import { t } from "@/lib/text";

const text = t.chat.proofs;

export type Proof = Schemas["Proof"];

export type Tone = "passed" | "failed" | "other";

export const toneOf = ({ state }: Proof): Tone =>
  state === "passed" || state === "failed" ? state : "other";

/** Un état qu'un agent plus récent ajouterait n'est jamais lu comme un succès. */
export function wordsOf({ kind, state, partial }: Proof): string {
  const name = text.kinds[kind] ?? text.otherKind;
  if (state === "passed" && partial) return name.partly;
  const several = kind === "tests" || kind === "types";
  const said = text.states[state] ?? text.states.unconfirmed;
  return `${name.name} ${said[several ? 1 : 0]}`;
}

/** Ce que le détail ajoute, ou `undefined`. */
export function noteOf({ state, label }: Proof): string | undefined {
  if (state === "stale") return text.stale;
  if (state === "unconfirmed") return label ? text.unproven : text.maybe;
  if (!(state in text.states)) return text.unknown;
  return undefined;
}

export function countsOf({ passed, failed, skipped }: Proof): string | undefined {
  const said = [
    passed != null && text.counts.passed(passed),
    !!failed && text.counts.failed(failed),
    !!skipped && text.counts.skipped(skipped),
  ].filter(Boolean);
  return said.length ? t.format.list(said) : undefined;
}

/** Il reste quelque chose à demander à l'outil. */
export const runnable = (items: Proof[]): boolean =>
  items.some(({ state }) => ["not_run", "stale", "unconfirmed"].includes(state));

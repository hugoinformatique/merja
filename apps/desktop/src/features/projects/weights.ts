import type { Account, Schemas, Session } from "@/lib/api";
import { count } from "@/lib/format";
import { t } from "@/lib/text";

export type Weight = Schemas["Weight"];
export type Part = Schemas["WeightPart"];
export type Item = Schemas["WeightItem"];
type Amount = Schemas["WeightAmount"];

const text = t.weight;

/** Un outil dont le départ se lit, et son compte s'il en a. */
export interface Weighed {
  key: string;
  name: string;
  tool: string;
  account?: string;
}

function named({ tool, label }: Account): string {
  const kind = t.shell.session.kinds[tool];
  return label === kind ? kind : `${kind}${t.format.comma}${label}`;
}

/** Les comptes connectés, puis les autres outils installés qui savent dire leur poids. */
export function weighed(
  accounts: Account[] | undefined,
  assistants: Schemas["Assistant"][] | undefined,
): Weighed[] {
  return [
    ...(accounts ?? [])
      .filter((account) => account.login === "logged_in")
      .map((account) => ({
        key: `${account.tool}:${account.id}`,
        name: named(account),
        tool: account.tool,
        account: account.id,
      })),
    ...(assistants ?? [])
      .filter(({ installed, weighs }) => installed && weighs)
      .map(({ id, name }) => ({ key: id, name, tool: id })),
  ];
}

/** À l'ouverture : l'outil de la dernière session de ce projet, sinon le premier. */
export function usual(choices: Weighed[], sessions: Session[]): Weighed | undefined {
  const recent = [...sessions].sort(
    (a, b) => (b.last_activity_ms ?? 0) - (a.last_activity_ms ?? 0),
  );
  for (const session of recent) {
    const found = choices.find(({ tool, account }) =>
      account ? account === session.account_id : tool === session.assistant,
    );
    if (found) return found;
  }
  return choices[0];
}

/** « 3,9 k », « environ 3,9 k » ou « inconnu ». */
export function amountOf(amount: Amount | null | undefined): string {
  if (!amount) return text.unknown;
  const tokens = count(amount.tokens);
  return amount.source === "measured" ? tokens : text.about_amount(tokens);
}

/**
 * Les parts à montrer, de la plus lourde à la plus légère, puis ce que l'outil ne détaille pas. Une
 * part vide ne dit rien.
 */
export function shown(weight: Weight): Part[] {
  return weight.parts
    .filter(({ amount, items }) => items.some(({ off }) => off) || (amount?.tokens ?? 1) > 0)
    .filter(({ amount, items }) => amount != null || items.length > 0)
    .sort(
      (a, b) =>
        Number(a.kind === "other") - Number(b.kind === "other") ||
        (b.amount?.tokens ?? 0) - (a.amount?.tokens ?? 0),
    );
}

/** Ce qui peut être coupé sans regret, le plus lourd d'abord. */
export function unused(weight: Weight): { kind: Part["kind"]; item: Item }[] {
  return weight.parts
    .flatMap(({ kind, items }) => items.map((item) => ({ kind, item })))
    .filter(({ item }) => item.advice === "never_used" && item.can_cut && !item.off)
    .sort((a, b) => (b.item.amount?.tokens ?? 0) - (a.item.amount?.tokens ?? 0));
}

/** La liste complète des coupures, avec ce changement. */
export function cutsWith(weight: Weight, kind: Part["kind"], name: string, off: boolean) {
  const cut = (of: Part["kind"]) => {
    const names = weight.parts
      .filter((part) => part.kind === of)
      .flatMap(({ items }) => items.filter((item) => item.off).map((item) => item.name))
      .filter((one) => of !== kind || one !== name);
    return of === kind && off ? [...names, name] : names;
  };
  return { mcp: cut("mcp"), skills: cut("skills") };
}

/**
 * Ce qu'on sait d'un élément, sous son nom. Deux consignes portent souvent le même : leur chemin les
 * distingue.
 */
export function noteOf(
  item: Item,
  sessions: number | null | undefined,
  kind: Part["kind"] = "mcp",
): string | null | undefined {
  if (kind === "instructions") return item.path;
  if (item.off) return text.off;
  if (item.advice === "duplicate") return text.duplicate;
  // Ce qui ne se coupe pas ne se juge pas.
  return item.can_cut && item.used != null && sessions ? text.used(item.used, sessions) : undefined;
}

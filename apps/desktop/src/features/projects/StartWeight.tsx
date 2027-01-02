import { CaretRight } from "@/ui/directed";
import { useState } from "react";
import { Section } from "@/app/Page";
import { useAccounts } from "@/features/tools/signIn";
import { useAssistants } from "@/features/tools/Assistants";
import type { Session } from "@/lib/api";
import { count, when } from "@/lib/format";
import { api, client, useAction, useApi } from "@/lib/server";
import { t } from "@/lib/text";
import { Button, FailureNotice, Select, Spinner, Switch } from "@/ui";
import css from "./weight.module.css";
import {
  amountOf,
  cutsWith,
  noteOf,
  shown,
  unused,
  usual,
  weighed,
  type Item,
  type Part,
  type Weight,
  type Weighed,
} from "./weights";

const text = t.weight;
/** Au-delà, la liste attend d'être demandée. */
const FIRST = 8;
const ADVISED = 3;

type Cut = (kind: Part["kind"], item: Item, off: boolean) => void;

/** Ce que pèse une session avant tout travail, et ce qu'on peut lui retirer. */
export function StartWeight({
  server,
  project,
  sessions,
}: {
  server: string;
  project: string;
  sessions: Session[];
}) {
  const accounts = useAccounts(server).data?.accounts;
  const choices = weighed(accounts, useAssistants(server).data);
  const [picked, setPicked] = useState<string>();
  const choice = choices.find(({ key }) => key === picked) ?? usual(choices, sessions);
  if (!accounts || !choice) return null;
  return (
    <Chosen
      key={choice.key}
      server={server}
      project={project}
      choice={choice}
      select={
        choices.length === 1 ? (
          <span className={css.quiet}>{choice.name}</span>
        ) : (
          <Select hiddenLabel label={text.tool} value={choice.key} onChange={setPicked}>
            {choices.map(({ key, name }) => (
              <option key={key} value={key}>
                {name}
              </option>
            ))}
          </Select>
        )
      }
    />
  );
}

function Chosen({
  server,
  project,
  choice,
  select,
}: {
  server: string;
  project: string;
  choice: Weighed;
  select: React.ReactNode;
}) {
  const query = new URLSearchParams({ tool: choice.tool });
  if (choice.account) query.set("account_id", choice.account);
  const path = `/v1/projects/${project}/weight?${query}`;
  const key = [server, "projects", path];
  const { data, error } = useApi<Weight>(server, "projects", path);
  const keep = (weight: Weight) => client.setQueryData(key, weight);
  const measure = useAction(async () => keep(await api<Weight>(server, "POST", path)));
  const cut = useAction(async (cuts: ReturnType<typeof cutsWith>) => {
    const body = { tool: choice.tool, account_id: choice.account ?? null, ...cuts };
    keep(await api<Weight>(server, "PUT", `/v1/projects/${project}/cuts`, body));
  });
  const measuring = data?.state === "measuring";
  const change: Cut = (kind, item, off) => {
    if (data && !cut.isPending) cut.mutate(cutsWith(data, kind, item.name, off));
  };
  return (
    <Section
      title={text.title}
      actions={
        <>
          {select}
          {data && (
            <Button busy={measuring || measure.isPending} onClick={() => measure.mutate(undefined)}>
              {data.measured_at_ms ? text.again : text.measure}
            </Button>
          )}
        </>
      }
    >
      {error && <FailureNotice failure={error} />}
      {!data && !error && <Spinner />}
      {data && (
        <>
          <Total weight={data} name={choice.name} />
          <Advised weight={data} onCut={change} />
          <Parts weight={data} onCut={change} />
        </>
      )}
      {(measure.error ?? cut.error) && <FailureNotice failure={(measure.error ?? cut.error)!} />}
    </Section>
  );
}

function Total({ weight, name }: { weight: Weight; name: string }) {
  const { state, total, first, measured_at_ms: at } = weight;
  if (state === "measuring") {
    return (
      <p className={css.quiet} role="status">
        <Spinner /> {text.measuring}
      </p>
    );
  }
  if (state === "needs_session") return <p className={css.quiet}>{text.needsSession(name)}</p>;
  if (!total) return <p className={css.quiet}>{at ? text.changed : text.about}</p>;
  const facts = [
    at != null && text.date(when(at)),
    first && text.first(count(first.tokens), when(first.at_ms)),
  ].filter(Boolean);
  return (
    <div>
      <p className={css.total}>
        {text[total.source === "measured" ? "measured" : "estimated"](count(total.tokens))}
      </p>
      <p className={css.quiet}>{facts.join(". ")}</p>
    </div>
  );
}

function Advised({ weight, onCut }: { weight: Weight; onCut: Cut }) {
  const list = unused(weight).slice(0, ADVISED);
  if (!list.length || !weight.sessions) return null;
  return (
    <ul className={css.advice}>
      {list.map(({ kind, item }) => (
        <li key={`${kind} ${item.name}`}>
          <p>{text.neverUsed(item.name, weight.sessions ?? 0, amountOf(item.amount))}</p>
          <Button onClick={() => onCut(kind, item, true)}>{text.cut}</Button>
        </li>
      ))}
    </ul>
  );
}

function Parts({ weight, onCut }: { weight: Weight; onCut: Cut }) {
  const parts = shown(weight);
  if (!parts.length) return null;
  const most = Math.max(...parts.map(({ amount }) => amount?.tokens ?? 0), 1);
  return (
    <>
      <ul className={css.parts}>
        {parts.map((part) => {
          const cut = part.items.filter(({ off }) => off).length;
          const line = (
            <>
              <i
                style={{ width: `${Math.max(1, (100 * (part.amount?.tokens ?? 0)) / most)}%` }}
                aria-hidden="true"
              />
              <span>
                {text.kinds[part.kind]}
                {part.items.length > 0 && (
                  <small>
                    {text.count(part.items.length)}
                    {cut > 0 && `${t.format.comma}${text.cutCount(cut)}`}
                  </small>
                )}
              </span>
              <span>
                {part.amount ? count(part.amount.tokens) : text.unknown}
                {part.amount && <small>{text.sources[part.amount.source]}</small>}
              </span>
            </>
          );
          return (
            <li key={part.kind}>
              {part.items.length > 0 ? (
                <details>
                  <summary>
                    <CaretRight size={11} weight="bold" aria-hidden="true" />
                    {line}
                  </summary>
                  <Items part={part} sessions={weight.sessions} onCut={onCut} />
                </details>
              ) : (
                <div>{line}</div>
              )}
            </li>
          );
        })}
      </ul>
      {parts.some(({ items }) => items.some((item) => item.can_cut)) && (
        <p className={css.quiet}>{text.scope}</p>
      )}
    </>
  );
}

function Items({
  part,
  sessions,
  onCut,
}: {
  part: Part;
  sessions: number | null | undefined;
  onCut: Cut;
}) {
  const [all, setAll] = useState(false);
  // Ce qui est coupé reste en vue : c'est là qu'on le rétablit.
  const listed = all ? part.items : part.items.filter((item, at) => at < FIRST || item.off);
  const rest = part.items.length - listed.length;
  return (
    <ul className={css.items}>
      {listed.map((item) => {
        const note = noteOf(item, sessions, part.kind);
        return (
          <li key={item.path ?? item.name} data-off={item.off || undefined}>
            <span title={item.path ?? undefined}>
              {item.name}
              {note && <small>{note}</small>}
            </span>
            <span className={css.amount}>{amountOf(item.amount)}</span>
            {(item.can_cut || item.off) && (
              <Switch
                label={text.load(item.name)}
                checked={!item.off}
                onChange={() => onCut(part.kind, item, !item.off)}
              />
            )}
          </li>
        );
      })}
      {rest > 0 && (
        <li>
          <Button variant="plain" onClick={() => setAll(true)}>
            {text.more(rest)}
          </Button>
        </li>
      )}
    </ul>
  );
}

import { useQuery, useQueryClient } from "@tanstack/react-query";
import { useId, useLayoutEffect, useRef, useState } from "react";
import { useCan } from "@/app/data";
import type { Schemas, Session } from "@/lib/api";
import { api, useAction, useLink } from "@/lib/server";
import { t } from "@/lib/text";
import type { Failure } from "@/lib/transport";
import { Button, FailureNotice } from "@/ui";
import css from "./chat.module.css";

const text = t.chat.topic;

type State = Schemas["TopicState"];
type Action = Schemas["TopicAction"];

/** La carte d'un changement de sujet. `onOpen` montre la session neuve que l'agent a ouverte. */
export function TopicCard({
  server,
  session,
  onOpen,
}: {
  server: string;
  session: Session;
  onOpen: (session: Session) => void;
}) {
  const client = useQueryClient();
  const path = `/v1/sessions/${session.id}/topic`;
  const key = [server, "sessions", "topic", session.id];
  const known = useCan(server)("sessions.topic");
  const online = useLink(server).state === "online";
  const shown = known && session.topic === true;
  const { data } = useQuery<State, Failure>({
    queryKey: key,
    queryFn: () => api<State>(server, "GET", path),
    enabled: shown && online,
    staleTime: 0,
  });
  const decide = useAction(async (action: Action | "copy") => {
    // Copiée d'abord : si le presse-papiers refuse, la carte reste.
    if (action === "copy") await navigator.clipboard.writeText(data?.topic?.request ?? "");
    const outcome = await api<Schemas["TopicOutcome"]>(server, "POST", path, {
      action: action === "copy" ? "close" : action,
    });
    await client.cancelQueries({ queryKey: key });
    client.setQueryData<State>(key, { topic: null });
    if (outcome.session) onOpen(outcome.session);
  });
  const topic = shown ? data?.topic : undefined;
  if (!topic) return null;
  const going = decide.isPending ? decide.variables : undefined;
  const act = (action: Action | "copy") => () => {
    if (!decide.isPending) decide.mutate(action);
  };
  return (
    <section className={css.topic} aria-label={text.title} key={topic.created_at_ms}>
      <p className={css.faint}>{text.title}</p>
      <h2 dir="auto">{topic.title}</h2>
      <Request request={topic.request} />
      {decide.error && <FailureNotice failure={decide.error} />}
      <div className={css.choose}>
        <Button variant="primary" busy={going === "open"} disabled={!online} onClick={act("open")}>
          {text.open}
        </Button>
        <Button busy={going === "copy"} disabled={!online} onClick={act("copy")}>
          {t.common.copy}
        </Button>
        <Button variant="plain" busy={going === "stay"} disabled={!online} onClick={act("stay")}>
          {text.stay}
        </Button>
      </div>
    </section>
  );
}

/** La demande, écrite par une IA : montrée telle quelle, sur trois lignes, puis en entier. */
function Request({ request }: { request: string }) {
  const id = useId();
  const box = useRef<HTMLParagraphElement>(null);
  const [open, setOpen] = useState(false);
  const [cut, setCut] = useState(false);
  useLayoutEffect(() => {
    const element = box.current;
    if (!element || open) return;
    const measure = () => setCut(element.scrollHeight > element.clientHeight + 1);
    const observer = new ResizeObserver(measure);
    observer.observe(element);
    return () => observer.disconnect();
  }, [request, open]);
  return (
    <div className={css.asked}>
      <p id={id} ref={box} data-open={open || undefined} tabIndex={open ? 0 : undefined}>
        {request}
      </p>
      {(cut || open) && (
        <Button
          variant="plain"
          aria-expanded={open}
          aria-controls={id}
          onClick={() => setOpen(!open)}
        >
          {open ? text.less : text.more}
        </Button>
      )}
    </div>
  );
}

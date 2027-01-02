import { ArrowSquareOut } from "@/ui/directed";
import { useEffect, useState } from "react";
import { useCan } from "@/app/data";
import { asksYou, labelOf, resumesAlone, talkOf } from "@/app/layout";
import { ChatView } from "@/features/chat/ChatView";
import type { Server, Session } from "@/lib/api";
import { api, client, useAction } from "@/lib/server";
import { t } from "@/lib/text";
import { FailureNotice, IconButton, Notice } from "@/ui";
import { useSessionsOf } from "./data";
import { Head, Loading, type Route } from "./Panel";
import css from "./panel.module.css";
import { openMerja } from "./shell";

const text = t.panel;

function stateOf(session: Session): string {
  if (session.state === "interrupted") return text.state.interrupted;
  if (asksYou(session)) return text.state.asking;
  if (resumesAlone(session)) return t.shell.session.resumes;
  return session.working ? text.state.working : text.state.idle;
}

export function Talk({
  servers,
  route,
  since,
  onBack,
}: {
  servers: Server[];
  route: Extract<Route, { page: "talk" }>;
  since: number;
  onBack: () => void;
}) {
  const { entries, pending, offline } = useSessionsOf(servers);
  const found = entries.find(
    ({ server, session }) => server.id === route.server && session.id === route.session,
  );
  // Hors ligne, la session n'est plus connue : la conversation reste, avec son dernier nom.
  const [kept, setKept] = useState(found);
  if (found && found.session !== kept?.session) setKept(found);
  const down = offline.some(({ id }) => id === route.server);
  const gone = !found && !down && !pending;
  useEffect(() => {
    if (gone) onBack();
  }, [gone, onBack]);
  const [agent, setAgent] = useState<string>();
  const reopen = useAction((id: string) =>
    api(route.server, "POST", `/v1/sessions/${id}/reopen`).then(() =>
      client.invalidateQueries({ queryKey: [route.server] }),
    ),
  );
  const shown = found ?? kept;
  const assistants = useCan(route.server)("chat.assistants");
  if (!shown) {
    return (
      <>
        <Head title={text.title} onBack={onBack} />
        <Loading />
      </>
    );
  }
  const { server, session } = shown;
  const open = (mode: "chat" | "terminal") =>
    openMerja({ server: server.id, session: session.id, mode });
  return (
    <>
      <Head
        title={labelOf(session)}
        detail={[down ? text.offline : stateOf(session), servers.length > 1 && server.name]
          .filter(Boolean)
          .join(" · ")}
        onBack={onBack}
      >
        <IconButton label={text.openIn} side="bottom" onClick={() => open("chat")}>
          <ArrowSquareOut size={16} />
        </IconButton>
      </Head>
      {route.unsent && <Notice tone="warn" title={text.new.unsent} />}
      {reopen.error && <FailureNotice failure={reopen.error} />}
      <div className={css.talk}>
        {talkOf(session, assistants) === "available" && (
          <ChatView
            server={server.id}
            session={session}
            active={since > 0}
            agent={agent}
            onAgent={setAgent}
            onTerminal={() => open("terminal")}
            onReopen={() => reopen.mutate(session.id)}
            onSettings={() => openMerja()}
            onOpen={(next) => openMerja({ server: server.id, session: next.id, mode: "chat" })}
            since={since}
            stopKey={false}
          />
        )}
      </div>
    </>
  );
}

import {
  ArrowCounterClockwise,
  ClockCounterClockwise,
  PencilSimple,
  Stop,
  UserSwitch,
} from "@phosphor-icons/react";
import { ArrowBendUpRight } from "@/ui/directed";
import { useState, type ReactElement } from "react";
import { useContinuable } from "@/features/chat/Recap";
import { keepsPoints } from "@/features/points/points";
import { PointsDialog } from "@/features/points/PointsDialog";
import { removeCopy } from "@/features/projects/git";
import { Toggle } from "@/features/settings/Toggle";
import { useAccounts } from "@/features/tools/signIn";
import type { Session } from "@/lib/api";
import { api, useAction } from "@/lib/server";
import { t } from "@/lib/text";
import { useCan, useProjects } from "./data";
import { homeOf, isVisitor, labelOf } from "./layout";
import { Button, Dialog, FailureNotice, Field, Menu, MenuItem, MenuSeparator } from "@/ui";

const text = t.shell.session;

export function SessionMenu({
  server,
  session,
  trigger,
  onReopen,
  onSwitch,
  onContinue,
}: {
  server: string;
  session: Session;
  trigger: ReactElement;
  onReopen: () => void;
  onSwitch: () => void;
  onContinue: () => void;
}) {
  const [dialog, setDialog] = useState<"rename" | "end" | "points">();
  const points = useCan(server)("sessions.points") && keepsPoints(session);
  const close = () => setDialog(undefined);
  const continuable = useContinuable(server)(session);
  const accounts = useAccounts(server).data?.accounts;
  // Changer de compte relance l'outil : seulement pour celui que Merja a lancé.
  const several =
    !isVisitor(session) &&
    (accounts?.filter((account) => account.tool === session.kind).length ?? 0) > 1;
  return (
    <>
      <Menu align="end" trigger={trigger}>
        <MenuItem icon={<PencilSimple size={15} />} onSelect={() => setDialog("rename")}>
          {text.rename}
        </MenuItem>
        {session.state === "interrupted" && (
          <MenuItem icon={<ArrowCounterClockwise size={15} />} onSelect={onReopen}>
            {text.reopen}
          </MenuItem>
        )}
        {continuable && (
          <MenuItem icon={<ArrowBendUpRight size={15} />} onSelect={onContinue}>
            {t.chat.recap.offer.title}
          </MenuItem>
        )}
        {several && (
          <MenuItem icon={<UserSwitch size={15} />} onSelect={onSwitch}>
            {t.shell.switch.entry}
          </MenuItem>
        )}
        {points && (
          <MenuItem icon={<ClockCounterClockwise size={15} />} onSelect={() => setDialog("points")}>
            {t.points.title}
          </MenuItem>
        )}
        <MenuSeparator />
        <MenuItem icon={<Stop size={15} />} tone="danger" onSelect={() => setDialog("end")}>
          {text.end}
        </MenuItem>
      </Menu>
      {dialog === "rename" && <Rename server={server} session={session} onClose={close} />}
      {dialog === "points" && <PointsDialog server={server} session={session} onClose={close} />}
      {dialog === "end" && <End server={server} session={session} onClose={close} />}
    </>
  );
}

interface DialogProps {
  server: string;
  session: Session;
  onClose: () => void;
}

function Rename({ server, session, onClose }: DialogProps) {
  const [name, setName] = useState(labelOf(session));
  // Vidé, le nom redevient automatique : un agent plus ancien ne sait pas le faire.
  const automatic = useCan(server)("sessions.title");
  const missing = !automatic && !name.trim();
  const rename = useAction((next: string | null) =>
    api(server, "PATCH", `/v1/sessions/${session.id}`, { name: next }),
  );
  return (
    <Dialog
      open
      onClose={onClose}
      title={text.renameTitle}
      footer={
        <>
          <Button onClick={onClose}>{t.common.cancel}</Button>
          <Button variant="primary" type="submit" form="rename-session" busy={rename.isPending}>
            {text.save}
          </Button>
        </>
      }
    >
      <form
        id="rename-session"
        onSubmit={(event) => {
          event.preventDefault();
          if (!missing && !rename.isPending) {
            rename.mutate(name.trim() || null, { onSuccess: onClose });
          }
        }}
      >
        <Field
          label={text.name}
          value={name}
          autoFocus
          onFocus={(event) => event.target.select()}
          error={missing ? text.nameMissing : null}
          hint={automatic ? text.nameAutomatic : undefined}
          onChange={(event) => setName(event.target.value)}
        />
      </form>
      {rename.error && <FailureNotice failure={rename.error} />}
    </Dialog>
  );
}

function End({ server, session, onClose }: DialogProps) {
  const project = homeOf(session, useProjects(server).data);
  const copied = session.project_path ? project : undefined;
  const [copy, setCopy] = useState(false);
  const end = useAction(async () => {
    await api(server, "DELETE", `/v1/sessions/${session.id}`);
    // L'agent garde de lui-même une copie qui contient du travail non enregistré.
    if (copied && copy) await removeCopy(server, copied.id, session.cwd).catch(() => undefined);
  });
  return (
    <Dialog
      open
      onClose={onClose}
      title={text.endTitle(labelOf(session))}
      footer={
        <>
          <Button onClick={onClose} autoFocus>
            {t.common.cancel}
          </Button>
          <Button
            variant="danger"
            busy={end.isPending}
            onClick={() => end.mutate(undefined, { onSuccess: onClose })}
          >
            {text.end}
          </Button>
        </>
      }
    >
      <p>{text.endBody}</p>
      <p>{text.endHint}</p>
      {copied && (
        <Toggle
          label={text.endCopy}
          body={text.endCopyBody}
          checked={copy}
          error={null}
          onChange={setCopy}
        />
      )}
      {end.error && <FailureNotice failure={end.error} />}
    </Dialog>
  );
}

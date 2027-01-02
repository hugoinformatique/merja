import { DotsThree, GitDiff, PencilSimple, Trash } from "@phosphor-icons/react";
import { ArrowUUpLeft } from "@/ui/directed";
import { useState } from "react";
import { useCan, useHome } from "@/app/data";
import { Section } from "@/app/Page";
import { PortButtons } from "@/features/ports/PortButton";
import { appsIn, type Apps } from "@/features/ports/ports";
import type { Project, Schemas } from "@/lib/api";
import { tilde } from "@/lib/format";
import { useAction } from "@/lib/server";
import { t } from "@/lib/text";
import {
  Button,
  Dialog,
  FailureNotice,
  Field,
  IconButton,
  Menu,
  MenuItem,
  MenuSeparator,
} from "@/ui";
import { removeCopy, setLabel } from "./git";
import css from "./projects.module.css";
import type { Names } from "./trees";

const text = t.shell.project;

type Copy = Schemas["Worktree"] & Schemas["WorktreeLabel"];

/** Le nom qu'une copie porte tant qu'on ne lui en donne pas : sa branche, à défaut son dossier. */
const automatic = (copy: Copy) => copy.branch ?? copy.path.slice(copy.path.lastIndexOf("/") + 1);
const nameOf = (copy: Copy) => copy.name ?? automatic(copy);

/** Les dossiers de travail du projet, avec le nom et la note que l'utilisateur leur donne. */
export function Copies({
  server,
  project,
  list,
  names,
  apps,
  onReview,
}: {
  server: string;
  project: Project;
  list: Schemas["Worktree"][];
  names: Names;
  apps: Apps;
  onReview: (folder: string) => void;
}) {
  const home = useHome(server);
  const can = useCan(server);
  const [open, setOpen] = useState<{ path: string; dialog: "label" | "remove" }>();
  const close = () => setOpen(undefined);
  const reset = useAction((copy: Copy) =>
    setLabel(server, project.id, copy.path, { name: null, note: copy.note ?? null }),
  );
  const copies = list.map((copy): Copy => {
    const known = names.at(copy.path);
    // Une copie apparue depuis la dernière lecture peut être rangée dans une autre.
    return known?.path === copy.path ? { ...copy, name: known.name, note: known.note } : copy;
  });
  // Seul, le dossier principal est déjà en haut de la page.
  if (copies.length < 2 && !copies.some(({ name, note }) => name ?? note)) return null;
  const chosen = copies.find(({ path }) => path === open?.path);
  return (
    <Section title={text.worktrees}>
      <ul className={css.rows}>
        {copies.map((copy) => {
          const path = tilde(copy.path, home);
          const removable = !copy.main && can("projects.copies");
          const labels = can("projects.labels");
          return (
            <li key={copy.path}>
              <span className={css.copy} title={copy.name ? path : undefined}>
                {copy.name ? <span dir="auto">{copy.name}</span> : <code>{path}</code>}
                {copy.note && (
                  <small dir="auto" title={copy.note}>
                    {copy.note}
                  </small>
                )}
              </span>
              <span className={css.side}>
                {copy.branch ?? text.detached}
                {copy.main && `${t.format.comma}${text.main}`}
              </span>
              {/* Celui du dossier principal est déjà en haut de la page. */}
              {!copy.main && (
                <PortButtons apps={apps} list={appsIn(apps.list, project, copy.path)} />
              )}
              {!copy.main && can("projects.commit") && (
                <IconButton label={t.review.copy(nameOf(copy))} onClick={() => onReview(copy.path)}>
                  <GitDiff size={15} />
                </IconButton>
              )}
              {(labels || removable) && (
                <Menu
                  align="end"
                  trigger={
                    <Button
                      variant="plain"
                      size="square"
                      aria-label={text.copyActions(nameOf(copy))}
                    >
                      <DotsThree size={18} weight="bold" />
                    </Button>
                  }
                >
                  {labels && (
                    <MenuItem
                      icon={<PencilSimple size={15} />}
                      onSelect={() => setOpen({ path: copy.path, dialog: "label" })}
                    >
                      {text.label}
                    </MenuItem>
                  )}
                  {labels && copy.name && (
                    <MenuItem icon={<ArrowUUpLeft size={15} />} onSelect={() => reset.mutate(copy)}>
                      {text.automatic}
                    </MenuItem>
                  )}
                  {labels && removable && <MenuSeparator />}
                  {removable && (
                    <MenuItem
                      icon={<Trash size={15} />}
                      tone="danger"
                      onSelect={() => setOpen({ path: copy.path, dialog: "remove" })}
                    >
                      {text.removeCopyAction}
                    </MenuItem>
                  )}
                </Menu>
              )}
            </li>
          );
        })}
      </ul>
      {reset.error && <FailureNotice failure={reset.error} />}
      {chosen && open?.dialog === "label" && (
        <Label server={server} project={project.id} copy={chosen} onClose={close} />
      )}
      {chosen && open?.dialog === "remove" && (
        <Remove server={server} project={project.id} copy={chosen} onClose={close} />
      )}
    </Section>
  );
}

interface DialogProps {
  server: string;
  project: string;
  copy: Copy;
  onClose: () => void;
}

function Label({ server, project, copy, onClose }: DialogProps) {
  // L'agent remplace les deux ensemble : ce qu'on n'a pas touché suit ce qui est écrit ailleurs.
  const [typedName, setName] = useState<string>();
  const [typedNote, setNote] = useState<string>();
  const name = typedName ?? copy.name ?? "";
  const note = typedNote ?? copy.note ?? "";
  const save = useAction((label: Schemas["WorktreeLabel"]) =>
    setLabel(server, project, copy.path, label),
  );
  return (
    <Dialog
      open
      onClose={onClose}
      title={text.labelTitle(automatic(copy))}
      footer={
        <>
          <Button onClick={onClose}>{t.common.cancel}</Button>
          <Button variant="primary" type="submit" form="label-copy" busy={save.isPending}>
            {t.shell.session.save}
          </Button>
        </>
      }
    >
      <form
        id="label-copy"
        className={css.label}
        onSubmit={(event) => {
          event.preventDefault();
          if (save.isPending) return;
          save.mutate(
            { name: name.trim() || null, note: note.trim() || null },
            { onSuccess: onClose },
          );
        }}
      >
        <Field
          label={text.labelName}
          value={name}
          maxLength={80}
          placeholder={automatic(copy)}
          autoFocus
          onFocus={(event) => event.target.select()}
          hint={text.nameAutomatic}
          onChange={(event) => setName(event.target.value)}
        />
        <label className={css.area}>
          <span>{text.labelNote}</span>
          <textarea
            rows={3}
            value={note}
            maxLength={2000}
            onChange={(event) => setNote(event.target.value)}
          />
        </label>
      </form>
      {save.error && <FailureNotice failure={save.error} />}
    </Dialog>
  );
}

function Remove({ server, project, copy, onClose }: DialogProps) {
  const remove = useAction(() => removeCopy(server, project, copy.path));
  return (
    <Dialog
      open
      onClose={onClose}
      title={text.removeCopyTitle(nameOf(copy))}
      footer={
        <>
          <Button onClick={onClose} autoFocus>
            {t.common.cancel}
          </Button>
          <Button
            variant="danger"
            busy={remove.isPending}
            onClick={() => remove.mutate(undefined, { onSuccess: onClose })}
          >
            {text.removeCopyAction}
          </Button>
        </>
      }
    >
      <p>{text.removeCopyBody}</p>
      {remove.error && <FailureNotice failure={remove.error} />}
    </Dialog>
  );
}

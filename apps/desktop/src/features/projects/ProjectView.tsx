import { FolderSimple, GitBranch, LinkSimple, Plus } from "@phosphor-icons/react";
import { useCan, useHome } from "@/app/data";
import { isActive, labelOf, resumesAlone, type View } from "@/app/layout";
import { NewSessionItems, type Launch } from "@/app/NewSession";
import { Page, Section } from "@/app/Page";
import { PortButtons } from "@/features/ports/PortButton";
import { appsIn, type Apps } from "@/features/ports/ports";
import type { Preset } from "@/features/routines/plan";
import { group, usePulls } from "@/features/pulls/pulls";
import { PullRows, type OpenPull } from "@/features/pulls/PullsView";
import { KindIcon } from "@/features/tools/icons";
import { ProjectUsage } from "@/features/usage/Projects";
import type { Project, Session } from "@/lib/api";
import { ago, tilde } from "@/lib/format";
import { t } from "@/lib/text";
import { Button, Disclosure, FailureNotice, Menu, Spinner } from "@/ui";
import { Copies } from "./Copies";
import { Files, syncText, useBranches, useDetail } from "./git";
import { Graph } from "./Graph";
import css from "./projects.module.css";
import { StartWeight } from "./StartWeight";
import { useNames } from "./trees";

const text = t.shell.project;

export function ProjectView({
  server,
  project,
  sessions,
  apps,
  onShow,
  onLaunch,
  onApart,
  onInstall,
  onPull,
  onPlan,
}: {
  server: string;
  project: Project;
  sessions: Session[];
  apps: Apps;
  onShow: (view: View) => void;
  onLaunch: (launch: Launch) => void;
  onApart: (project: Project) => void;
  onInstall: () => void;
  onPull: OpenPull;
  onPlan: (preset: Preset) => void;
}) {
  const home = useHome(server);
  const can = useCan(server);
  const names = useNames(server, [project.id]);
  const detail = useDetail(server, project.id);
  const git = detail.data?.git ?? project.git;
  const { asked, mine, others } = group(usePulls(server).data, project.id);
  const pulls = [...asked, ...mine, ...others].slice(0, 5);
  return (
    <Page
      title={project.name}
      actions={
        <>
          {can("routines") && (
            <Button onClick={() => onPlan({ cwd: project.path })}>{t.routines.program}</Button>
          )}
          <Menu
            align="end"
            trigger={
              <Button variant="primary">
                <Plus size={15} aria-hidden="true" />
                {t.shell.session.new}
              </Button>
            }
          >
            <NewSessionItems
              server={server}
              cwd={project.path}
              launch={onLaunch}
              onInstall={onInstall}
              onApart={project.git?.head ? () => onApart(project) : undefined}
            />
          </Menu>
        </>
      }
    >
      <div className={css.facts}>
        <span>
          <FolderSimple size={15} aria-hidden="true" />
          <code>{tilde(project.path, home)}</code>
          <PortButtons apps={apps} list={appsIn(apps.list, project, project.path)} />
        </span>
        {git && (
          <span>
            <GitBranch size={15} aria-hidden="true" />
            {t.format.list([
              names.folder(project.path),
              git.branch ?? text.detached,
              syncText(git).toLowerCase(),
            ])}
          </span>
        )}
        {detail.data?.remote_url && (
          <span>
            <LinkSimple size={15} aria-hidden="true" />
            <code>{detail.data.remote_url}</code>
          </span>
        )}
      </div>
      {detail.error && <FailureNotice failure={detail.error} />}
      {sessions.length > 0 && (
        <Section title={text.sessions}>
          <ul className={css.rows}>
            {sessions.map((session) => (
              <li key={session.id}>
                <button type="button" onClick={() => onShow({ kind: "session", id: session.id })}>
                  <KindIcon of={session} />
                  <span className={css.main}>{labelOf(session)}</span>
                  <span className={css.side}>
                    {resumesAlone(session)
                      ? t.shell.session.resumes
                      : isActive(session)
                        ? t.shell.session.active
                        : session.last_activity_ms && ago(session.last_activity_ms)}
                  </span>
                </button>
              </li>
            ))}
          </ul>
        </Section>
      )}
      {pulls.length > 0 && (
        <Section title={t.pulls.title}>
          <PullRows list={pulls} onOpen={onPull} />
        </Section>
      )}
      <ProjectUsage server={server} project={project.id} />
      {can("projects.weight") && (
        <StartWeight key={project.id} server={server} project={project.id} sessions={sessions} />
      )}
      {git ? (
        <>
          <Section
            title={text.changes}
            actions={
              can("projects.commit") &&
              Boolean(detail.data?.files.length) && (
                <Button onClick={() => onShow({ kind: "review", project: project.id })}>
                  {t.review.open}
                </Button>
              )
            }
          >
            {detail.data ? <Files detail={detail.data} /> : !detail.error && <Spinner />}
          </Section>
          <Section title={text.history}>
            <Graph server={server} project={detail.data ?? project} limit={24} />
          </Section>
          <Branches server={server} project={project.id} />
          <Copies
            server={server}
            project={project}
            list={detail.data?.worktrees ?? []}
            names={names}
            apps={apps}
            onReview={(folder) => onShow({ kind: "review", project: project.id, folder })}
          />
        </>
      ) : (
        <p className={css.quiet}>{text.notGit}</p>
      )}
    </Page>
  );
}

function Branches({ server, project }: { server: string; project: string }) {
  const { data, error } = useBranches(server, project);
  const local = data?.filter((branch) => !branch.remote) ?? [];
  const remote = data?.filter((branch) => branch.remote) ?? [];
  const list = (branches: typeof local) => (
    <ul className={css.rows}>
      {branches.map((branch) => (
        <li key={branch.name}>
          <GitBranch size={15} aria-hidden="true" />
          <span className={css.main}>
            {branch.name}
            {branch.current && (
              <span className={css.quiet}>
                {t.format.comma}
                {text.current}
              </span>
            )}
          </span>
          <span className={css.side}>
            {!branch.remote && `${syncText(branch)}${t.format.comma}`}
            {branch.last_commit && ago(branch.last_commit.committed_at_ms)}
          </span>
        </li>
      ))}
    </ul>
  );
  if (!error && local.length + remote.length === 0) return null;
  return (
    <Section title={text.branches}>
      {error && <FailureNotice failure={error} />}
      {list(local)}
      {remote.length > 0 && (
        <Disclosure label={`${text.remoteBranches} (${remote.length})`}>{list(remote)}</Disclosure>
      )}
    </Section>
  );
}

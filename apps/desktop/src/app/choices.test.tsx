import { QueryClientProvider } from "@tanstack/react-query";
import { act, cleanup, render, screen } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { afterEach, beforeEach, expect, test, vi } from "vitest";
import { client, handle } from "@/lib/server";
import { setTransport, type Transport } from "@/lib/transport";
import { Menu } from "@/ui";
import { NewSessionItems } from "./NewSession";

const launch = vi.fn();
const install = vi.fn();

/** Le menu ouvert, quand l'agent répond ceci sur ses outils. */
async function open(tools: Promise<unknown>) {
  setTransport({
    call: (_: string, { path }: { path: string }) =>
      path.startsWith("/v1/tools") ? tools : Promise.resolve(null),
  } as unknown as Transport);
  render(
    <QueryClientProvider client={client}>
      <Menu trigger={<button>Ouvrir</button>}>
        <NewSessionItems
          server="s"
          cwd="/home/demo/site"
          launch={launch}
          onInstall={install}
          onApart={undefined}
        />
      </Menu>
    </QueryClientProvider>,
  );
  await userEvent.click(screen.getByRole("button", { name: "Ouvrir" }));
}

beforeEach(() => {
  act(() => handle({ type: "link", server: "s", status: { state: "online", via: "tunnel" } }));
});
afterEach(() => {
  cleanup();
  client.clear();
  launch.mockReset();
  install.mockReset();
});

test("outils pas encore lus : rien n'est dit absent, et la session se lance", async () => {
  await open(new Promise(() => undefined));
  await userEvent.click(await screen.findByRole("menuitem", { name: "Claude Code" }));
  expect(launch).toHaveBeenCalledWith(expect.objectContaining({ kind: "claude" }));
  expect(install).not.toHaveBeenCalled();
});

test("outil absent : le menu le dit et mène à l'installation", async () => {
  await open(Promise.resolve([{ id: "claude", installed: false }]));
  await userEvent.click(await screen.findByRole("menuitem", { name: "Claude Code, à installer" }));
  expect(install).toHaveBeenCalled();
  expect(launch).not.toHaveBeenCalled();
});

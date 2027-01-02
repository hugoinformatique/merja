import type { Measure, Schemas } from "../api";
import { here } from "./computer";

type Phase = Schemas["SecurityPhase"];
interface MeasureText {
  label: string;
  off: string;
  on: (by?: string) => string;
  unknown: (by?: string) => string;
}

const active = (by?: string) => (by ? `On, with ${by}` : "On");

const measures: Record<Measure, MeasureText> = {
  ssh: {
    label: "Key-only sign-in",
    off: "Passwords are accepted, and bots are trying them.",
    on: () => "SSH refuses passwords.",
    unknown: () => "Merja goes through Tailscale and can’t see what SSH accepts elsewhere.",
  },
  firewall: {
    label: "Firewall",
    off: "None on this server. Your host’s firewall can’t be seen from here.",
    on: active,
    unknown: (by) => `${by ?? "A firewall"} is running, but Merja can’t tell what it lets through.`,
  },
  bans: {
    label: "Automatic banning",
    off: "Nothing stops an address that keeps trying to sign in.",
    on: active,
    unknown: (by) => `${by ?? "A tool"} is running, but doesn’t seem to watch SSH.`,
  },
  updates: {
    label: "Security updates",
    off: "They wait for someone to install them.",
    on: (by) => (by ? `Installed automatically, with ${by}` : "Installed automatically"),
    unknown: () => "Unknown state.",
  },
};

const password =
  "Type your server password, then press Enter. Nothing shows while you type and Merja doesn’t save it. Closing this window cancels the settings.";
const phases: Record<Phase, string> = {
  applying: "Server protection",
  confirm: "Merja is checking your access",
  done: "The settings are in place",
  undone: "The server rolled back",
  cancelled: "Nothing was changed",
  failed: "The settings couldn’t be applied",
};

export const security = {
  section: "Server protection",
  measures,
  ports: "Ports to leave open",
  portsBody: "Everything else is closed to the internet. SSH, which Merja uses, stays open.",
  udp: (port: number) => `${port} UDP`,
  unnamed: "unknown program",
  docker: "Docker bypasses the firewall",
  dockerBody:
    "A port published by a container stays visible to everyone. Publish it on 127.0.0.1 to keep it private.",
  key: "Keep a second way in",
  keyBody: `You can only get in with a key, like the one on ${here}. First check that your host’s rescue console opens.`,
  obstacles: {
    system: {
      title: "Set this up yourself on this server",
      body: "Merja can only apply these settings on Debian and Ubuntu.",
    },
    admin: {
      title: "These settings need an administrator",
      body: "Your account doesn’t seem to be one. Send the script to whoever manages this server.",
    },
  } satisfies Record<Schemas["Obstacle"], { title: string; body: string }>,
  phases,
  help: {
    applying: password,
    confirm:
      "Nothing to do: Merja reconnects to check your access. Keep this window open. Without an answer within three minutes, the server rolls back.",
    done: "",
    undone:
      "No new connection succeeded. SSH and the firewall are as before, your access is intact.",
    cancelled: "Your settings stayed the same.",
    failed: "The details are in the terminal. SSH and the firewall weren’t touched.",
  } satisfies Record<Phase, string>,
  after: {
    applying: "The terminal closed before the end. SSH and the firewall go back to how they were.",
    confirm: "The terminal closed before the end. SSH and the firewall go back to how they were.",
    done: "",
    undone:
      "No new connection succeeded. SSH and the firewall are as before, your access is intact. Try again with one setting at a time to find the one that blocks.",
    cancelled: "Your settings stayed the same.",
    failed: "SSH and the firewall weren’t touched. Try again in a few minutes.",
  } satisfies Record<Phase, string>,
  notes: {
    firewall_kept: "A firewall was already set up on this server: Merja left it as it was.",
    bans_kept: "Banning already has its own settings: Merja left them as they were.",
    ssh_kept: "SSH already follows specific rules: Merja left them as they were.",
    ssh_refused: "SSH rejected the new settings: it keeps its own.",
    firewall_refused: "The firewall didn’t start on this server: it stayed off.",
    bans_refused: "fail2ban didn’t start: its setting was removed.",
  } as Record<string, string>,
  reboot: "A server reboot is needed to finish its updates.",
  script: "Read the script before running it",
  submit: "Protect the server",
};

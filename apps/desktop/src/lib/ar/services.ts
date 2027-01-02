import { plural } from "./plural";
import { here } from "./computer";
import { locale } from "../language";

const list = new Intl.ListFormat(locale(), { type: "conjunction" });

export const services = {
  title: "Service status",
  loading: "Reading status pages",
  offline: "Merja will know which tools to follow as soon as the server is back.",
  refresh: "Refresh now",
  readAt: (when: string) => `Read ${when}`,

  verdict: {
    failing: (vendors: string[]) =>
      vendors.length === 1
        ? `${vendors[0]} reports an incident`
        : `${list.format(vendors)} report an incident`,
    failingBody:
      "If a tool is responding badly right now, this is probably why. Your server has nothing to do with it.",
    calm: "Your providers report no outage",
    calmBody:
      "If a tool stops responding, first check on your side: account signed out, limit reached, server offline. A very recent outage may also not be reported yet.",
    watch: "No ongoing outage on your tools",
    watchBody: "One provider still has an open item, described below.",
    partial: (names: string[]) => `Couldn’t read the status of ${list.format(names)}`,
    partialBody: "The other providers report no outage. Merja keeps retrying on its own.",
    unknown: "The status pages aren’t responding",
    unknownBody: `Check the internet connection of ${here}, then refresh the status.`,
  },

  yours: "Your tools",
  others: "Other tools",
  apart: "Check online",
  apartBody: "Merja can’t read the status of these providers.",
  noPage: "No published page",
  page: "Official page",
  openPage: (name: string) => `Open the ${name} status page`,

  levels: {
    operational: "Operational",
    maintenance: "Under maintenance",
    degraded: "Degraded",
    partial_outage: "Partial outage",
    major_outage: "Major outage",
    unknown: "Unknown status",
  },
  recovering: "Recovered, being monitored",
  phases: {
    investigating: "Looking for the cause.",
    identified: "Cause found, fix in progress.",
    monitoring: "Fix in place, being monitored.",
    maintenance: "Maintenance in progress.",
    other: "In progress.",
  },
  since: (when: string) => `Incident opened ${when}.`,
  uncertain: (vendor: string) => `${vendor} doesn’t say which services are affected.`,
  said: (vendor: string, when: string | undefined) =>
    `Message from ${vendor}${when ? `, ${when}` : ""}`,
  noDetail: (vendor: string) => `${vendor} hasn’t published an explanation yet.`,
  elsewhere: (count: number, vendor: string) =>
    `${plural(count, "other incident", "other incidents")} at ${vendor}, with no reported link to this tool`,

  banner: (vendor: string, tool: string, state: string) =>
    `${vendor} reports an incident on ${tool}: ${state.charAt(0).toLowerCase()}${state.slice(1)}`,
  bannerBody: "Your server has nothing to do with it.",
  details: "View the incident",
};

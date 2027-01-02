import type { Schemas } from "@/lib/api";
import { on } from "../platform";

type Service = Schemas["VoiceService"];

export const voice = {
  title: "Dictation",
  dictate: "Dictate",
  cancel: "Cancel dictation",
  finish: "Finish dictation",
  asking: "Opening the microphone",
  recording: "Recording",
  silent: "The microphone hears nothing",
  writing: "Transcribing",
  retry: "Try again",
  dismiss: "Close",

  services: {
    openai: "OpenAI",
    groq: "Groq",
    wispr: "Wispr Flow",
    own: "My server",
  } satisfies Record<Service, string>,
  service: "Transcription service",
  none: "No service chosen. The microphone button in the chat will ask you for one.",
  choose: "Choose a service",
  change: "Change",
  summary: (service: string, language: string | undefined) =>
    language ? `${service}, ${language}` : `${service}, language detected automatically`,

  remote:
    "Your voice goes from your server to this service, which transcribes it and bills the usage to your account. Merja doesn’t keep the recording.",
  local:
    "Your voice only goes to this address. Works with whisper.cpp, faster-whisper, LocalAI and any service compatible with the OpenAI API.",
  key: "API key",
  keyKept: "Already saved",
  keyHint: "It stays on your server and can’t be read back.",
  keyHintWispr:
    "Wispr Flow grants its API keys on request. A subscription to its app doesn’t include one.",
  keyOptional: "Key (optional)",
  getKey: (service: string) => `Create a key at ${service}`,
  url: "Address",
  urlHint: `As seen from your server. If the server does the transcription itself: http://127.0.0.1:8080. If it’s ${on("your Mac", "your PC")}: its Tailscale address.`,
  model: "Model (optional)",
  modelHint: "Fill in if your server offers several.",
  language: "Spoken language",
  anyLanguage: "Detected automatically",
  save: "Test and save",
  saving: "Testing",
  forget: "Forget this service",
};

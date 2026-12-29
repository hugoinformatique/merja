import { describe, expect, it, test } from "vitest";
import { clipboardGesture, pasted } from "./paste";

test("un collage ne peut ni se fermer seul ni envoyer de séquence", () => {
  expect(pasted("texte\u001b[201~\rrm -rf x\r")).toBe("texte[201~\rrm -rf x\r");
  expect(pasted("a\u009b201~b\u0003\u007f")).toBe("a201~b");
  expect(pasted("é 日本\tdeux\r\nlignes 👍")).toBe("é 日本\tdeux\r\nlignes 👍");
});

describe("presse-papiers hors du Mac", () => {
  const gesture = (key: string, held: KeyboardEventInit, selected = false) =>
    clipboardGesture(new KeyboardEvent("keydown", { key, ...held }), selected);

  it("copie une sélection, et laisse sinon Ctrl+C interrompre le programme", () => {
    expect(gesture("c", { ctrlKey: true }, true)).toBe("copy");
    expect(gesture("c", { ctrlKey: true })).toBeNull();
    expect(gesture("C", { ctrlKey: true, shiftKey: true })).toBe("copy");
  });

  it("colle avec ou sans Maj, mais ne prend pas AltGr pour Ctrl", () => {
    expect(gesture("v", { ctrlKey: true })).toBe("paste");
    expect(gesture("V", { ctrlKey: true, shiftKey: true })).toBe("paste");
    expect(gesture("v", { ctrlKey: true, altKey: true })).toBeNull();
    expect(gesture("v", {})).toBeNull();
  });
});

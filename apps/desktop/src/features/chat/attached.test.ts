import { describe, expect, it } from "vitest";
import { attached } from "./attached";

const path = (name: string, folder = "0a") =>
  `/h/.local/state/merja/files/abc-1/${folder.repeat(16)}/${name}`;
const plain = (name: string) => ({ name, extracted: false });
const read = (name: string) => ({ name, extracted: true });

describe("fichiers joints d'un message", () => {
  it("montre le nom à la place du chemin ajouté à la fin", () => {
    expect(attached(`Relis ceci\n${path("devis 2.pdf")}\n${path("notes.txt")}`)).toEqual({
      text: "Relis ceci",
      files: [plain("devis 2.pdf"), plain("notes.txt")],
    });
  });

  it("retire la phrase écrite pour un message sans texte", () => {
    expect(attached(`Fichier joint :\n${path("a.zip")}`)).toEqual({
      text: "",
      files: [plain("a.zip")],
    });
    expect(attached(`Fichiers joints :\n${path("a")}\n${path("b")}`).text).toBe("");
  });

  it("laisse tels quels les autres chemins, et ceux cités au milieu", () => {
    const cited = `Ouvre ${path("a.txt")} puis /etc/hosts`;
    expect(attached(cited)).toEqual({ text: cited, files: [] });
    const middle = `${path("a.txt")}\net dis-moi`;
    expect(attached(middle)).toEqual({ text: middle, files: [] });
    expect(attached("/h/files/abc/123/court.txt").files).toEqual([]);
  });

  it("ne montre que l'original quand son texte est à côté de lui", () => {
    expect(attached(`Relis\n${path("facture.pdf.md")}\n${path("facture.pdf")}`)).toEqual({
      text: "Relis",
      files: [read("facture.pdf")],
    });
    expect(attached(`Fichiers joints :\n${path("facture.md")}\n${path("facture")}`)).toEqual({
      text: "",
      files: [read("facture")],
    });
  });

  it("retire ce que l'agent dit de l'original à l'outil", () => {
    const original = `${path("facture.pdf")} (original, seulement si le texte ne suffit pas)`;
    expect(attached(`Relis\n${path("facture.pdf.md")}\n${original}`)).toEqual({
      text: "Relis",
      files: [read("facture.pdf")],
    });
    expect(attached(path("devis (original).pdf")).files).toEqual([plain("devis (original).pdf")]);
  });

  it("retire ce que l'agent dit d'un PDF sans texte", () => {
    const scan = `${path("scan.pdf")} (aucun texte à extraire, à ouvrir tel quel)`;
    expect(attached(`Fichier joint :\n${scan}`)).toEqual({ text: "", files: [plain("scan.pdf")] });
  });

  it("lit aussi ce qu'un agent a écrit en anglais", () => {
    const original = `${path("a.pdf")} (original, only if the text is not enough)`;
    expect(attached(`Attached files:\n${path("a.pdf.md")}\n${original}`)).toEqual({
      text: "",
      files: [read("a.pdf")],
    });
    const scan = `${path("scan.pdf")} (no text to extract, open it as is)`;
    expect(attached(`Attached file:\n${scan}`)).toEqual({ text: "", files: [plain("scan.pdf")] });
  });

  it("laisse un fichier seul tel quel", () => {
    expect(attached(path("facture.pdf")).files).toEqual([plain("facture.pdf")]);
    expect(attached(path("facture.pdf.md")).files).toEqual([plain("facture.pdf.md")]);
  });

  it("garde un .md joint par l'utilisateur, rangé dans un autre dossier", () => {
    const message = `${path("facture.pdf.md", "0b")}\n${path("facture.pdf")}`;
    expect(attached(message).files).toEqual([plain("facture.pdf.md"), plain("facture.pdf")]);
  });

  it("reconnaît chaque paire parmi plusieurs fichiers", () => {
    const message = [
      path("a.pdf.md"),
      path("a.pdf"),
      path("notes.md", "0b"),
      path("b.pdf.md", "0c"),
      path("b.pdf", "0c"),
    ].join("\n");
    expect(attached(message).files).toEqual([read("a.pdf"), plain("notes.md"), read("b.pdf")]);
  });
});

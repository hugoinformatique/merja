import { questions } from "./questions.ts";
import { site } from "./site.config.ts";

/**
 * Ce que la page dit aux moteurs et aux agents, en schema.org.
 * Rien d'autre que ce qui se lit déjà sur le site ou sur hugoinformatique.fr : ni note, ni avis, ni chiffre.
 */
export type Kind = "WebPage" | "AboutPage" | "ContactPage" | "FAQPage";

/** Le même identifiant que sur hugoinformatique.fr : un seul et même éditeur. */
const publisher = { "@id": "https://hugoinformatique.fr/#business" };

export function schema(page: { url: string; title: string; description: string; kind: Kind }) {
  const at = (path: string) => new URL(path, page.url).href;
  const website = { "@id": at("/#site") };
  const app = { "@id": at("/#app") };
  const home = page.kind === "FAQPage";

  const nodes: object[] = [
    {
      "@type": "Organization",
      ...publisher,
      name: "Hugo Informatique",
      url: "https://hugoinformatique.fr",
      logo: "https://hugoinformatique.fr/logo.png",
      email: "contact@hugoinformatique.fr",
      vatID: "FR05929893246",
      identifier: { "@type": "PropertyValue", propertyID: "SIRET", value: "92989324600025" },
      contactPoint: {
        "@type": "ContactPoint",
        contactType: "customer support",
        email: "contact@hugoinformatique.fr",
        url: at("/contact/"),
        availableLanguage: "fr",
      },
      sameAs: [
        "https://github.com/hugoinformatique",
        "https://www.linkedin.com/in/hugoinformatique",
        "https://g.page/r/CU7QpmFc4GveEAE",
      ],
    },
    { "@type": "WebSite", ...website, name: "Merja", url: at("/"), inLanguage: "fr", publisher },
    {
      "@type": page.kind,
      "@id": `${page.url}#page`,
      url: page.url,
      name: page.title,
      description: page.description,
      inLanguage: "fr",
      isPartOf: website,
      about: app,
      ...(home && {
        mainEntity: questions.map(({ question, answer }) => ({
          "@type": "Question",
          name: question,
          acceptedAnswer: { "@type": "Answer", text: answer },
        })),
      }),
    },
  ];

  if (home) {
    nodes.push({
      "@type": "SoftwareApplication",
      ...app,
      name: "Merja",
      description: page.description,
      url: at("/"),
      image: at("/partage.png"),
      applicationCategory: "DeveloperApplication",
      operatingSystem: "macOS 13 ou plus récent, Windows 10 et 11 (64 bits)",
      softwareRequirements: "Un serveur Linux accessible en SSH et un compte chez l’éditeur de l’outil IA",
      softwareHelp: { "@type": "CreativeWork", url: at("/aide/") },
      inLanguage: "fr",
      isAccessibleForFree: true,
      offers: { "@type": "Offer", price: "0", priceCurrency: "EUR" },
      license: "https://www.apache.org/licenses/LICENSE-2.0",
      ...(site.download && { downloadUrl: site.download }),
      ...(site.code && { sameAs: site.code }),
      publisher,
    });
  }

  return { "@context": "https://schema.org", "@graph": nodes };
}

/** Écrit dans une balise script : « < » y est échappé, rien ne peut la fermer avant la fin. */
export const inline = (data: object) => JSON.stringify(data).replace(/</g, "\\u003c");

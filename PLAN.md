# Merja : plan

Mis à jour le 26/12/2026. Le détail technique est dans [ARCHITECTURE.md](ARCHITECTURE.md), les changements
dans [CHANGELOG.md](CHANGELOG.md).

Une étape est terminée quand son critère est rempli **et** que `cargo fmt`, `clippy`, les tests, ESLint et
`tsc` sont au vert, que la documentation est à jour en français et en anglais, avec le CHANGELOG.

L'essentiel est codé et testé sous Linux. Ce qui manque presque partout est l'essai sur un vrai Mac.

| Étape | État | Terminée quand |
|---|---|---|
| 1. Agent complet | terminée le 22/12/2026 | une session survit à la mort et à la mise à jour de l'agent et se reprend à l'octet près, une version cassée revient seule à la précédente, la désinstallation ne laisse aucun fichier |
| 2. Configuration guidée | codée, menée au bout une fois sur un Mac | l'adresse et l'utilisateur suffisent pour arriver à « Tout est prêt », sans ouvrir un terminal |
| 3. Terminaux | codée | on ferme le Mac pendant que Claude travaille, on le rouvre, et l'écran est exact |
| 4. Projets et Git | codée | on part d'un VPS vide et on ouvre Claude dans un dépôt cloné depuis l'app |
| 5. Consommation, MCP, skills et consignes | codée | chaque chiffre affiché se retrouve à la main dans sa source, et le reste indique « indisponible » |
| 6. Mises à jour | agent : testé de bout en bout ; app : passée de la 0.1.0 à la 0.2.1 sur un Mac | le Mac passe d'une version à la suivante en un clic, sessions intactes |
| 7. Publication | 1.1.1 dans les Releases, sans certificat Apple | le .dmg des Releases s'installe et s'ouvre sur un Mac |
| 8. Mode chat | codée, face à un faux Claude Code dans l'app | une vraie tâche est menée dans le chat, avec une question et une autorisation, puis retrouvée au terminal |
| 9. Accompagner un débutant | codée | on installe une skill, on corrige un réglage signalé et on suit le parcours « Je ne sais pas » |
| 10. Autres outils, comptes et serveurs MCP | codée | on installe un outil du catalogue, on met Claude Code à jour avec une session ouverte et on reconnecte un serveur MCP |
| 11. Suivre les agents d'un coup d'œil | codée | sur un Mac, l'icône passe de « travaille » à « question » puis « terminé », et une branche avance à l'écran pendant que l'agent travaille |
| 12. Plusieurs comptes | codée | on atteint une vraie limite, on continue la conversation sur un second abonnement, et l'usage est compté sur le bon compte |
| 13. Apps en développement | codée | sur un Mac, on lance `npm run dev` dans deux worktrees et chaque bouton ouvre la bonne page, rechargement à chaud compris |
| 14. Sécuriser le serveur | codée, essayée sur de vrais Debian et Ubuntu en conteneurs | un VPS neuf n'accepte plus que les clés, filtre ses ports et bannit les essais répétés, sans jamais avoir perdu la connexion |
| 15. Un Mac comme serveur | non commencée | voir plus bas |
| 16. État des services | codée, pages réelles lues, incident passé rejoué | pendant une vraie panne d'un fournisseur, le bandeau l'annonce dans la session concernée |
| 17. Pull requests | codée, lecture essayée sur de vrais dépôts publics | à deux sur un vrai dépôt, une pull request est relue, corrigée puis fusionnée depuis Merja |
| 18. App iPhone | codée, essayée dans un simulateur, installée par TestFlight en test interne | sur un vrai iPhone, app fermée et téléphone verrouillé, on autorise une commande depuis l'île et l'agent repart |
| 19. Images, dictée et demandes à la suite | codée, face à des outils et des services simulés | on dicte une demande, on y joint une capture, on la met à la suite, et elle part Mac fermé |
| 20. Plusieurs serveurs sur le Mac | codée | deux serveurs reliés, une question posée sur l'un s'annonce pendant qu'on travaille sur l'autre |
| 21. Copies, équipes, relecture et commit | codée, face à des agents simulés et de vrais dépôts Git | une équipe de vrais agents travaille chacun dans sa copie, son travail est relu puis enregistré depuis Merja |
| 22. Apps en développement sur l'iPhone | codée, essayée dans un simulateur | sur un vrai iPhone, en réseau mobile, on parcourt l'app et on en montre une capture à l'agent |
| 23. Tâches programmées et demandes enregistrées | codée, face à un faux Claude Code | une tâche part à son heure, Mac fermé, avec un vrai agent |
| 24. Recherche et résumé du jour | codée, sur des journaux d'essai | on retrouve et rouvre une vraie conversation de plusieurs semaines |
| 25. Retour en arrière | codée, face à des outils simulés et de vrais dépôts | on défait le travail d'un vrai agent, puis on annule ce retour |
| 26. Tickets GitHub | codée, face à un faux `gh` | un vrai ticket est confié et aboutit à une pull request |
| 27. Panneau de la barre de menus | codé, ouverture constatée sur un Mac de GitHub | à la main sur un Mac, on répond à une autorisation sans quitter l'app en cours |
| 28. Quoi de neuf | codé sur le Mac et l'iPhone, essayé en navigateur et en simulateur | après une vraie mise à jour, la fenêtre s'ouvre une seule fois |
| 29. Mains libres et Siri | codées, essayées dans un simulateur | sur un vrai iPhone, on mène un échange en voiture et Siri répond verrouillé |
| 30. Apple Watch et « Continuer » | codées, montre essayée sur une vraie Apple Watch | sur une vraie montre, un message part une seule fois, iPhone en poche |
| 31. Annotation du site | codée, essayée dans un simulateur | sur un vrai iPhone, l'agent reçoit une capture annotée au doigt |
| 32. Écrans 0.5 sur l'iPhone | codés | on programme, retrouve, défait et confie un ticket depuis un vrai iPhone |
| 33. CarPlay | codé, inactif, aucun écran exécuté | Apple accorde le droit et une conversation se mène dans une voiture |
| 34. Agents lancés hors de Merja | codé, essayé avec les vrais Claude Code, Codex et Mistral Vibe | une session Gemini connectée se lit et se pilote en mode chat |
| 35. Piloter l'agent depuis un autre programme | codé, essayé par la socket locale | un autre outil ouvre, suit et ferme ses sessions pendant une semaine sans passer par tmux |
| 36. Limites et choix du compte | codé, relevé essayé sur de vrais comptes, équipe comprise | sur un vrai choix, le compte conseillé est celui dont le reste allait être perdu |
| 37. Effort conseillé | codé sur le Mac et l'iPhone ; lecture et changement essayés avec les vrais outils | un débutant ouvre une session avec un effort adapté sans connaître le mot « effort » |
| 38. Attendre sans boucle, sorties courtes | codé sur le Mac et l'iPhone ; une vraie CI attendue sans boucle par Claude Code, Codex et Vibe | un agent de chaque outil attend une CI sans boucle et reprend seul |
| 39. Passation et changement de sujet | codé sur le Mac et l'iPhone ; Claude vers Codex et vers Vibe essayé, 11 tests cachés sur 11 | une session neuve reprend le travail sans rien réexpliquer, y compris de Claude vers Codex |
| 40. PDF en texte | codé sur le Mac et l'iPhone ; réponses aussi justes, trois à cinq fois moins de contexte relu par Claude Code et Codex sur un article de 15 pages, du temps seulement pour Vibe ; Gemini à prouver | la même question sur le même PDF reçoit une réponse aussi juste avec nettement moins de tokens, avec les quatre outils |
| 41. Preuve de fin | codée sur le Mac et l'iPhone ; aucun faux vert avec de vrais Claude Code, Codex et Vibe (tests passés, code modifié ensuite, sortie coupée, contrôles demandés) ; Gemini à prouver | aucun faux vert sur des journaux d'essai de chaque outil |
| 42. Poids de départ | codée sur le Mac et l'iPhone ; coupures prouvées avec de vraies sessions Claude Code, Codex et Vibe, à 1 % près de la première réponse pour Claude Code ; un serveur MCP coupé dans une conversation Codex à prouver, Gemini ne le permet pas | le poids affiché est proche du contexte réel de la première réponse, et une coupure le fait baisser |
| 43. Captures allégées | codée ; mesurée avec Claude Code (Opus, Sonnet) et Codex (astra, luna), autant de défauts trouvés ; écartée pour Haiku et Mistral Vibe, sans objet pour Gemini CLI ; Fable à prouver | moins de tokens par contrôle visuel, et les défauts d'un écran d'essai sont toujours repérés |

### Étapes 37 à 43 : de meilleurs résultats, avec moins de tokens

Ces étapes valent pour tous les outils. Chaque fonction est cherchée d'abord dans Merja, avant ou autour de l'outil ; sinon en
outil que l'IA appelle, par le serveur MCP « merja » et par une commande courte pour ceux qui n'ont pas de MCP ; un réglage ou un
hook propre à un outil n'est qu'un complément. Un outil qui ne sait pas faire quelque chose n'en montre pas l'option.

- Une branche et une pull request par étape, dans l'ordre. Le gain est mesuré avant et après sur un cas réel : une fonction sans
  gain n'est pas gardée.
- Merja agit seul quand le résultat ne change pas, et demande avant de toucher à une conversation ou à un réglage.
- Aucun outil MCP ne lance de commande : elle passerait à côté des autorisations de l'IA.
- Les descriptions des outils ajoutés tiennent ensemble dans environ 600 tokens.

## App Windows

| Étape | État | Terminée quand |
|---|---|---|
| 44. L'app Windows sert vraiment | essayée par un script sur des Windows de GitHub, face à un vrai Ubuntu | sur un vrai PC, on configure un serveur et on travaille dans une session |
| 45. Publication | dans la 1.2.0 ; le passage à la version suivante est essayé avec une clé jetable | l'installateur est dans les Releases et passe seul d'une version à la suivante |

Ce qui change et ce qui reste à vérifier : [docs/fr/windows.md](docs/fr/windows.md).

## Comment c'est testé

- **Agent** : vrais tmux, Git, Claude Code et Codex, dans des dossiers personnels jetables. Coupures en
  plein flux, agent tué, mise à jour défectueuse, adresses interdites, jeton révoqué, dépôt hostile.
- **Connexion** : par clé face à un vrai OpenSSH, par mot de passe et par question PAM face à un serveur de
  test, refus, retours arrière et reprise après abandon.
- **Interface** : dans Chromium face au vrai agent, sous la politique de contenu (CSP) de l'app livrée, et
  mise en page dans WebKit sous Linux.
- **Mises à jour de l'app** : archive modifiée, signée par une autre clé ou pour une autre version refusée
  par le script de publication.
- **Protection du serveur** : le script est appliqué à de vrais Debian 12 et 13, Ubuntu 22.04 et 24.04 jetables, avec
  leurs vrais SSH, `ufw` et `fail2ban` : réglages gardés, retour arrière, terminal fermé en route, serveur coupé net
  pendant l'attente, deux passages à la fois.
- **Changement de version** : un vrai agent 0.5.0, sans systemd, n'est pas remplacé sans accord ; mis à jour en 0.6.0, ramené
  à la 0.5.0, puis remis à jour, il garde son terminal ouvert.
- **App livrée** : sur un Mac de GitHub, elle démarre et reste ouverte 15 secondes.
- **App iPhone** : modèles Swift et vraies réponses de l'agent comparés sous Linux ; sur un Mac de GitHub, liaison
  épinglée face à un faux agent, parcours et captures dans un simulateur, île comprise.

## Pas encore testé

- Effort changé depuis l'app dans une vraie session Codex, et sur un vrai Mac ou un vrai iPhone.
- Gemini connecté à un vrai compte. Une limite atteinte suivie d'un nouveau relevé.
- Tâches programmées, retour en arrière et tickets avec de vrais agents et un vrai dépôt GitHub.
- Panneau de la barre de menus utilisé à la main sur un Mac.
- Mains libres et Siri sur un vrai iPhone.
- « Continuer » depuis une vraie notification, annotation et écrans 0.5 sur de vrais appareils ; CarPlay, inactif sans le droit d'Apple.
- Sur un Mac : ouverture du .dmg téléchargé, veille et réveil, raccourcis avec ⌘, fluidité, thème de la
  fenêtre, lecture des offres par le `curl` de macOS.
- Icône de la barre de menus sur un vrai Mac : rendu, animation, fenêtre fermée puis rouverte.
- Refus d'une mise à jour mal signée, sur un vrai Mac.
- Dictée : le micro sous macOS et iOS, et un vrai compte OpenAI, Groq, Wispr Flow ou un vrai Whisper.
- Une équipe de vrais agents, du partage à la réunion des branches. Reprise d'une demande après une vraie limite.
- Commit dans un projet avec Husky, pre-commit, Git LFS ou une signature GPG.
- Le chat de l'app face à un vrai Claude Code ou Codex, de bout en bout.
- Protection d'un vrai VPS loué chez un hébergeur, puis redémarrage.
- Passage d'une conversation entre deux vrais abonnements, après une vraie limite atteinte.
- Pull requests : connexion à GitHub menée au bout depuis l'app, avis et fusion sur un vrai dépôt, file de
  fusion, dépôt d'une organisation avec authentification unique (SSO).
- Sur un vrai iPhone : QR code, liaison par Tailscale, envois d'Apple, île app fermée, Face ID, retour haptique,
  Trousseau partagé avec les extensions, app en développement en réseau mobile.
- Connexion à un vrai compte pour chaque outil du catalogue, et reconnexion MCP menée au bout.
- Binaires ARM64, compilés seulement. Signature Apple.
- VPS sans systemd autre que simulé, vrai redémarrage de la machine, vraie commande `sudo` de l'app.

Les hypothèses et ce qui se passe si elles sont fausses : `ARCHITECTURE.md`, section 11.

## Un Mac comme serveur

L'accueil propose « Sur une machine à moi » mais refuse un Mac : l'agent est écrit pour Linux.

- **Bloquant** : binaire et tmux pour macOS, service par `launchd` au lieu de systemd, chemin du programme
  sans `/proc`, détection du système avant l'installation.
- **À adapter** : processus d'une session (nécessaire au chat), mesures du serveur, commandes d'envoi,
  Homebrew, mise en veille du Mac.
- **Vérification** : la compilation peut se faire sous Linux ; tout le reste demande un Mac.

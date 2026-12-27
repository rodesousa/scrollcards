# Scrollcards — spec (brouillon vivant)

Nom de travail : scrollcards (à renommer). Fichier mis à jour au fil de la discussion.
Référence visuelle : schéma Excalidraw de Roberto (écran mobile + branches + backend).

## 1. Le problème

Remplacer le scroll passif (Instagram, etc.) par un scroll dont le contenu est choisi
ou généré par l'utilisateur. Trois usages, un seul feed :

1. Suivre un flux RSS — je colle l'URL d'un flux, ses articles arrivent dans une pastille.
2. Créer du contenu — je donne des PDF/liens + un prompt, le backend génère du contenu
   dans une nouvelle pastille.
3. Apprendre — je donne une matière + un prompt, le backend génère des fiches
   question/réponse, revues avec les notes d'Anki (FSRS) dans le feed.

Un article du feed peut aussi être transformé en fiches (« apprendre ça »).

## 2. Décisions prises

- D1 Backend : Elixir / Phoenix, Postgres, Oban OSS pour les jobs, Phoenix.PubSub pour
  les événements internes. Dev local sur sa machine ; prod sur une VM plus tard.
- D2 Front : Phoenix d'abord (LiveView, dans la même app) pour valider le produit en
  local. Android plus tard. Le feed est un scroll vertical.
- D3 FSRS côté serveur (source de vérité : la fiche + son état FSRS). Librairie Elixir :
  fsrs_ex (port py-fsrs, FSRS-6) — déjà en place.
- D4 Comptes utilisateurs avec login. Plusieurs users possibles, chacun avec ses
  pastilles. Pas d'inscription dans l'app, pas d'admin pour l'instant : les comptes
  sont créés à la main en console (mix run / iex).
- D5 Les jobs lents (fetch, extraction, génération) passent tous par Oban.
- D6 Génération côté backend : appels LLM directs depuis Elixir via ReqLLM (pas d'agent
  CLI, pas de sous-processus). Endpoint OpenAI-compatible (Nous, clé dans
  ~/.hermes/auth.json ou env NOUS_API_KEY), modèle configurable
  (:generation_model, défaut deepseek/deepseek-v4.1-flash-1214).
- D7 Pas de discovery web : la matière vient de l'utilisateur (PDF, liens, articles
  d'un flux). Un sujet seul n'est pas un cas d'usage du MVP.
- D8 Fiches multimédia : la question peut être accompagnée d'une image ou d'un schéma.
  Médias content-addressed (sha256), voir §3bis.
- D9 Écran principal : barre de pastilles (ronds) en haut = une pastille par source.
  Toucher une pastille affiche dans la zone principale (le feed) uniquement les
  contenus de cette pastille. Pas de vue « toutes les pastilles » pour l'instant.
  Le rond « + » sert uniquement à ajouter (ouvre le menu).
- D10 Un contenu venant d'un flux RSS = l'article entier, lisible dans l'app
  (texte + images), pas un simple titre + extrait + lien.
- D11 Apprentissage : le backend génère des fiches question/réponse. On voit la
  question (avec image/schéma possible), puis on peut afficher la réponse.
  Les fiches s'affichent dans le feed, comme les contenus.
- D12 Le rond « + » ouvre un menu avec 3 options : « je veux apprendre un truc »,
  « suivre un flux RSS », « créer un contenu ».
- D13 « Suivre un flux RSS » : l'utilisateur colle directement l'URL du flux.
  Le nom de la pastille est déduit du flux (titre du canal RSS) — pas de champ nom.
- D14 Le swipe droite/gauche s'applique uniquement aux fiches, pas aux contenus.
- D15 Flux « je veux apprendre un truc » : modal qui propose d'ajouter du contenu
  (fichiers locaux ou liens) + un textarea pour le prompt + un bouton envoyer.
  Une nouvelle pastille est créée : elle affiche le contenu ou « en cours ».
  Génération asynchrone ; c'est le backend qui produit tout le contenu.
- D16 Notation des fiches : les 4 notes d'Anki (à revoir / difficile / bien / facile),
  même algo que Anki (FSRS). Swipe droite/gauche en plus des boutons.
- D17 « Créer un contenu » (PDF + liens + prompt) : le backend génère du contenu, en
  plusieurs sujets. Le prompt donne les règles de ce qu'on souhaite. À peaufiner.
- D18 Une demande « créer un contenu » crée UNE nouvelle pastille ; ses contenus vivent
  dedans (ex. demande sur One Piece → pastille One Piece). Une autre demande crée une
  autre pastille (ex. « les filles de One Piece » → nouvelle pastille).
- D19 Le nom de la pastille est saisi dans la modal, et peut être renommé ensuite.
- D20 Sur un article du feed, action « apprendre ça » : génère des fiches à partir de
  cet article, dans une NOUVELLE pastille. Ouvre une modal avec un textarea pour le
  prompt et un champ pour le nom de la pastille.
- D21 Pas d'état lu / non lu pour l'instant (pas de badge, pas de contenu marqué vu).
- D22 Dans une pastille, les contenus s'affichent du plus récent au plus ancien.
- D23 Pour une pastille de fiches : ordre et sélection = ceux d'Anki/FSRS (les fiches
  dues d'abord, l'algo décide).
- D24 Seed : un jeu de données de démo est fourni (voir §5).
- D25 Le nombre de contenus/fiches n'est plus fixe : le modèle choisit le plan (liste de
  titres ou de questions) d'après la consigne et la matière, borné à 10 par demande.
- D26 Génération en deux étapes : (1) plan → les éléments sont créés en statut
  « en_cours » (squelettes visibles dans le feed) ; (2) corps/réponse générés par
  élément, d'abord les 3 premiers tout de suite (warm-up), puis à la demande quand la
  carte devient visible (hook JS Need + IntersectionObserver → event « need »).
- D27 Limites multi-user : file Oban « llm » concurrence 2 (file « default » pour le
  reste), plan en priorité 0 / corps en priorité 1, plafond 3 jobs llm en vol par user
  (au-delà : reporté de 15 s), clé unique (kind, id) par élément, timeout 180 s par
  appel (échec → statut erreur, slot libéré).
- D28 La modal n'accepte qu'UN fichier local à la fois (max_entries 1). Les liens
  restent ajoutables un par un (ligne avec x).
- D29 Anti-gaspillage au scroll : le hook Need attend ~1 s de visibilité avant de
  demander le corps (dwell) ; si la carte quitte l'écran avant, rien n'est demandé ;
  si elle quitte l'écran alors que son job est encore en attente, le job Oban est
  supprimé (GenerationQueue.cancel_body).
- D30 Un seul élément de matière par demande, quelle que soit sa provenance : un
  fichier local OU un lien externe (pas les deux, pas deux liens). Les deux boutons
  disparaissent dès qu'un élément existe ; un ✕ sur la ligne l'enlève.
- D31 Sous la barre de pastilles, avant le feed : barre de métadonnées de la pastille
  sélectionnée = nombre de contenus (ou de fiches), bouton « Réglages » (modal : nom,
  type, source, prompt) et bouton « Archiver » (archived_at ; la pastille sort de la
  barre et n'est plus listée ; on passe à la pastille suivante).
- D32 Pastille de fiches : bouton « + Questions » → modal (textarea prompt + bouton
  Confirmer) → nouveau plan sur la MÊME pastille, questions ajoutées à la suite
  (positions continuées). Les questions déjà présentes sont exclues : listées dans le
  prompt LLM ET filtrées côté serveur (comparaison en minuscules).
- D33 La modal Réglages liste tous les titres de la pastille (question pour une fiche,
  titre pour un contenu) avec un ✕ par titre qui supprime l'élément (fiche ou contenu)
  et rafraîchit la liste et le compteur.

## 3. Modèle de données (vocabulaire : user, pastille, contenu, fiche, révision)

- user          : email, password_hash (bcrypt/argon), timestamps.
- pastille      : user_id, name, kind (flux | contenu | fiches), status
                  (en_cours | prete | erreur), url (pour un flux), position, timestamps.
- contenu       : pastille_id, title, body (article : texte), source_url,
                  published_at, position, timestamps.
- fiche         : pastille_id, question, reponse, source_contenu_id (nullable),
                  position, timestamps. (Media côté question via fiche_media.)
- fiche_state   : fiche_id (unique), state, step, stability, difficulty, due_at,
                  last_review_at, reps, lapses, timestamps.  ← état FSRS
- review_log    : fiche_id, rating (again|hard|good|easy), reviewed_at,
                  state_before, state_after, due_before, due_after,
                  stability_after, difficulty_after, timestamps.
- generation_job: pastille_id, user_id, kind (fiches | contenu | flux), prompt,
                  inputs (fichiers/liens), status (queued|running|done|failed),
                  error, timestamps.
- media         : sha256, mime, bytes, width, height, origin (pdf_figure|web_image|
                  generated|screenshot), alt, timestamps. Fichier sur disque ./data/media.
- fiche_media   : fiche_id, media_id, side (question), position, caption.

## 3bis. Médias

Images possibles sur une fiche : figure extraite du PDF source (pdfimages / pdftoppm),
image d'une page web ou capture, image générée par le backend, miniature YouTube.
Stockage content-addressed : clé = sha256, URL stable /media/<sha>.webp, dédup
gratuite. Conversion webp ≤ 1200 px par un job. Un object store (RustFS/S3) n'est pas
nécessaire au volume visé (quelques centaines de Mo) ; la sauvegarde hors machine
compte plus.

## 4. Parcours

Créer du contenu : + → « créer un contenu » → modal (PDF/liens + prompt + nom) →
pastille status=en_cours → job → contenus générés → pastille prête → pastille dans la
barre, contenus visibles dans le feed (plus récent en haut).

Apprendre un truc : + → « je veux apprendre un truc » → modal (fichiers/liens + prompt
+ nom) → pastille en_cours → job → fiches (question [+ image], réponse) →
pastille prête.

Apprendre ça : sur un article → modal (prompt + nom) → nouvelle pastille → fiches.

Suivre un flux : + → « suivre un flux RSS » → URL du flux → pastille (nom = titre du
flux) → fetch des articles (job) → contenus lisibles dans l'app.

Révision : dans une pastille de fiches, on affiche la question, on révèle la réponse,
puis 4 notes (Anki) + swipe droite/gauche (su / oublié) → serveur applique FSRS.

## 5. Seed

Jeu de données de démo (D24) : juste un user (email + mot de passe) créé par le seed.
Pas de pastilles, pas de contenus, pas de fiches dans le seed.

- D34 (idée à cadrer, pas encore codée) Discovery sans matière : autoriser une demande
  sans fichier ni lien (ex. « parle-moi des dernières avancées du nucléaire »). La
  génération s'appuie alors sur deux outils maison exécutés côté backend (api ReqLLM /
  tool loop, pas d'agent) : `web_search` (API de recherche : Tavily / Brave / Exa /
  SearXNG / ddgs ; renvoie N URLs) puis `fetch` (Scrollcards.Extraction sur les k=3..5
  meilleures URLs, texte borné). Les pages lues deviennent `documents` → même pipeline
  plan/body ; top-k, fraîcheur et coût bornés ; jamais de réponse « de mémoire seule »
  pour une demande d'actualité. Les sources utilisées sont enregistrées avec le job
  (url, title, date) et affichables dans Réglages + source_url des contenus.
  Le prompt ne change pas : les pages sont de la matière, pas des consignes.
- D35 (fait) Recherche web implicite : pas de 4e entrée de menu. Quand la demande n'a
  ni matière (ni fichier, ni lien, ni article) et que le prompt est non vide, Workers.Plan
  appelle Tavily (`Scrollcards.WebSearch`, engagement TAVILY_API_KEY ou .env du repo) avec
  le prompt comme requête, garde les 4 premières URLs, les extrait (Extraction) et les
  passe comme `documents` ; les sources (url, title) sont stockées dans le job.inputs et
  affichées dans Réglages (section « Sources web »). La modal affiche un libellé quand la
  matière est vide. Testé : « dernières avancées du nucléaire » → 8 fiches, 4 sources.
- D36 (fait) Recherche web : (1) cadrage — `Generation.research/1` demande au LLM
  `{"queries": [1..3 requêtes courtes], "freshness": "day|week|month|any"}` ; (2) Tavily
  une recherche par requête (`topic: news` + `days` 2/7/31 si freshness ≠ any), fusion,
  dédoublonnage, tri par date décroissante, 4 URLs ; (3) extraction avec la date dans
  l'en-tête du document ; (4) le plan renvoie un champ `source` (index du document) par
  élément → `contenus.source_url` / `fiches.source_url` (nouvelle colonne), lien « source »
  sur la carte et dans la liste des titres de Réglages. Demandes avec matière : inchangées.
  Testé : « Trouver moi les derniere news de lfi » → requêtes « LFI actualité… », freshness
  week, 6 contenus de décembre avec sources BFM/Yahoo/elyseescope.
- D37 (fait) Figures SVG des fiches : le prompt `body_fiche` demande en plus un champ
  `svg` optionnel (null si inutile) → même appel, pas d'appel en plus ; nettoyage
  (`SvgSanitize` : pas de script/foreignObject/iframe/on*/liens) puis stockage media
  content-addressed `priv/static/media/<sha>.svg` + `fiche_media` (side « figure »).
  Bouton « Dessin » sur la carte (à côté de Source) : si la fiche a une figure → l'affiche
  (toggle), sinon → job Oban `Workers.Figure` (prompt `figure_fiche`) puis image via
  PubSub. Style imposé : viewBox 800×450, fond transparent, texte clair (#e5e7eb).
  Idem sur les contenus : `body_contenu` renvoie `svg` optionnel, stockage via
  `contenus.figure_media_id` (migration 20261227160000), bouton « Dessin » par contenu
  (`toggle_contenu_figure`, worker `Figure` avec `kind: contenu`).
  D39 Les figures SVG ne concernent QUE les contenus (pastilles flux RSS / contenu).
  Plus de dessin pour les fiches (questions) : bouton retiré, `body_fiche` ne demande
  plus de `svg`, plus de stockage de figure pour les fiches. Le canvas demandé est
  carré (viewBox 0 0 800 800), polices généreuses, 4 blocs max.
  D38 (fait) Carte de contenu à deux onglets (pastilles) : « Texte » | « Dessin ».
  « Texte » = corps de l'article ; « Dessin » = la figure si elle existe, sinon un
  bouton centré « Générer le dessin » (`generate_contenu_figure`, statut « Dessin en
  cours… »). Plus de bouton Dessin dans le pied de carte (il reste « source ↗ » et
  « Apprendre ça »).

- D40 (fait) PWA : `priv/static/manifest.webmanifest` (standalone, portrait, thème
  #09090b, icônes 192/512 générées) + `priv/static/sw.js` (coquille + cache des assets,
  jamais /live ni /users), enregistré dans app.js ; métas iOS/Android dans la racine
  (theme-color, apple-touch-icon, apple-mobile-web-app-capable, viewport-fit=cover).
  Statics `manifest.webmanifest` et `sw.js` exposés par Plug.Static.

- D41 Sécurité (durcissements) : rate limit login par IP (10 échecs / 15 min, ETS
  `LoginRateLimit` supervisé, message « Trop de tentatives ») ; logout en POST avec
  CSRF (plus de GET /logout) ; suppression de fiche scoping par pastille
  (`get_fiche_by_pastille!`) ; uploads limités aux extensions .pdf .txt .md .docx
  (fin du stockage HTML/SVG exécutable dans /uploads).

## 6. Questions ouvertes

- Q1 Révision hors ligne : file locale ou ts-fsrs côté client ? (plus tard, Android)
- Q2 iOS : comment plus tard.
- Q3 Ingestions : YouTube (transcription), podcasts, newsletters — au MVP ou pas ?
- Q4 LLM : budget à cadrer (les appels passent par la clé Nous du compte).
- Q5 Contrat de génération (job → résultat JSON + médias) et où tourne l'agent.
- Q7 Discovery sans matière (D34) : backend de recherche gratuit (SearXNG maison, ddgs
  keyless) vs API payante (Tavily/Exa/Brave), et top-k par défaut.

## 7. Déploiement (plus tard)

Pour l'instant : dev local, rien de déployé. Plus tard : VM cloud sans k3s
(Docker Compose ou mix release + systemd, Caddy pour TLS).

## 8. État de l'implémentation (POC)

Fait (Phoenix 1.8, LiveView, Postgres, Oban, fsrs_ex) :
- users + login (bcrypt, session) ; /login, /logout ; seed = 1 user (demo@scrollcards.dev).
- barre de pastilles + bouton « + » → menu 3 options → modals (créer un contenu,
  apprendre un truc, suivre un flux RSS) ; « Apprendre ça » sur chaque contenu.
- pastille status en_cours → prete via jobs Oban ; PubSub rafraîchit l'écran.
- génération en 2 étapes : `Workers.Plan` (extraction matière → plan → éléments
  « en_cours » → warm-up 3 corps) puis `Workers.Body` (corps d'un contenu / réponse
  d'une fiche, à la demande via l'event « need » du hook JS Need). Plan : `plan_contenu`
  / `plan_fiches` ; corps : `body_contenu` / `body_fiche`. Cap 10 items, 3 jobs llm en
  vol par user, file llm concurrence 2, priorités, unicité (kind,id), timeout 180 s.
- contenus.status / fiches.status (en_cours | prete | erreur) ; une fiche n'entre dans
  la file FSRS (fiche_state) qu'une fois sa réponse prête.
- flux RSS réel (Req + SweetXml) : titre du flux → nom de la pastille, articles entiers.
- matière extraite avant génération (`Scrollcards.Extraction`) : liens HTTP (Req + Floki,
  texte lisible) et fichiers locaux (PDF via pdftotext, txt/md) ; le texte part dans le
  prompt LLM ; pour un contenu, source_url = premier lien. Modal : deux boutons
  « Fichier local » / « Lien externe », chaque ajout = une ligne avec un x pour supprimer.
- fiches : question → réponse → 4 notes + swipe (hook Swipe : droite=good, gauche=again),
  état FSRS + review_logs en base, file = fiches dues.
- tables media / fiche_media créées, pas encore utilisées dans l'UI.

Pas encore :
- génération : appels LLM directs (`Scrollcards.Generation.LLM` → ReqLLM, endpoint
  OpenAI-compatible Nous, réponse JSON) ; `Scrollcards.Generation.Stub` reste utilisé
  en test.
- images/schémas sur les fiches, renommage de pastille, purge/rafraîchissement
  périodique des flux.

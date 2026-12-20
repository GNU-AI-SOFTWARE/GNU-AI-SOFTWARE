#!/usr/bin/env python3
"""
launch_inference.py — Initialise et gère un workspace ontologique personnel.

Le workspace (par défaut ~/workspace) organise la vie de l'utilisateur selon
une ontologie à quatre branches :

    workspace/
    ├── inbox/                    # boîte de réception GTD
    ├── projets/                  # gestion de projets
    ├── casquettes/               # rôles / "casquettes" (pro, perso, asso...)
    ├── developpement-personnel/ # développement personnel
    ├── contexte/                 # notes de contexte stockées par le LLM
    └── ontologie.json            # manifeste décrivant l'ontologie

Commandes :
    python3 launch_inference.py init                 # crée le workspace
    python3 launch_inference.py note <branche> <titre> <contenu...>
    python3 launch_inference.py list                 # liste les notes de contexte
    python3 launch_inference.py branche <nom>       # crée une sous-branche
    python3 launch_inference.py db put <branche> <titre> <contenu...>
    python3 launch_inference.py db get [branche]    # lecture de la base /db
    python3 launch_inference.py url <url> [branche] # charge une URL dans la base
    python3 launch_inference.py auto                # ingère toutes les URL de ~/db/urls.txt
    python3 launch_inference.py install-cron [cron] # planifie « auto » (défaut : 0 * * * *)
    python3 launch_inference.py inbox <texte...>    # capture GTD dans la boîte de réception
    python3 launch_inference.py inbox list          # liste les éléments à traiter
    python3 launch_inference.py projet <nom> <description...>
    python3 launch_inference.py casquette <nom> <description...>
"""

import fcntl
import json
import os
import re
import subprocess
import sys
import urllib.request
from datetime import datetime, timezone
from html.parser import HTMLParser
from pathlib import Path

WORKSPACE = Path.home() / "workspace"
DB_DIR = Path.home() / "db"          # base de données du workspace (~/db)
DB_FILE = DB_DIR / "workspace.json"

ONTOLOGIE = {
    "nom": "Workspace ontologique personnel",
    "version": "1.1",
    "branches": {
        "inbox": {
            "description": "Boîte de réception GTD : tout y est capturé avant traitement.",
            "sous-branches": [],
        },
        "projets": {
            "description": "Gestion des projets (objectifs, tâches, échéances, ressources).",
            "sous-branches": ["en-cours", "termines", "idees"],
        },
        "casquettes": {
            "description": "Rôles assumés par la personne (professionnel, bénévole, familial...).",
            "sous-branches": [],
        },
        "developpement-personnel": {
            "description": "Développement personnel (habitudes, apprentissages, bien-être).",
            "sous-branches": ["habitudes", "apprentissages", "bien-etre"],
        },
        "contexte": {
            "description": "Notes de contexte stockées par le LLM pour ses inférences.",
            "sous-branches": [],
        },
    },
}


def init(workspace: Path = WORKSPACE) -> None:
    """Crée l'arborescence complète du workspace et le manifeste ontologique."""
    for branche, spec in ONTOLOGIE["branches"].items():
        for sous in spec["sous-branches"]:
            (workspace / branche / sous).mkdir(parents=True, exist_ok=True)
        else:
            (workspace / branche).mkdir(parents=True, exist_ok=True)

    manifeste = workspace / "ontologie.json"
    data = dict(ONTOLOGIE)
    data["cree_le"] = datetime.now(timezone.utc).isoformat()
    manifeste.write_text(
        json.dumps(data, indent=2, ensure_ascii=False), encoding="utf-8"
    )
    print(f"Workspace initialisé : {workspace}")
    for branche in ONTOLOGIE["branches"]:
        print(f"  ├── {branche}/")


def note(branche: str, titre: str, contenu: str, workspace: Path = WORKSPACE) -> None:
    """Ajoute une note de contexte dans une branche du workspace."""
    if branche not in ONTOLOGIE["branches"]:
        sys.exit(f"Branche inconnue : {branche!r}. "
                 f"Branches valides : {', '.join(ONTOLOGIE['branches'])}")
    dossier = workspace / branche
    dossier.mkdir(parents=True, exist_ok=True)
    horodatage = datetime.now(timezone.utc).strftime("%Y%m%dT%H%M%S")
    nom_fichier = f"{horodatage}_{titre.lower().replace(' ', '_')}.md"
    chemin = dossier / nom_fichier
    corps = f"# {titre}\n\n- branche : {branche}\n- date : {horodatage}\n\n{contenu}\n"
    chemin.write_text(corps, encoding="utf-8")
    print(f"Note enregistrée : {chemin}")


def list_notes(workspace: Path = WORKSPACE) -> None:
    """Liste toutes les notes de contexte du workspace."""
    dossier = workspace / "contexte"
    if not dossier.exists():
        print("Aucune note de contexte (workspace non initialisé).")
        return
    notes = sorted(dossier.glob("*.md"))
    if not notes:
        print("Aucune note de contexte pour le moment.")
        return
    print(f"Notes de contexte ({len(notes)}) :")
    for n in notes:
        print(f"  - {n.name}")


def branche(nom: str, parent: str = "casquettes", workspace: Path = WORKSPACE) -> None:
    """Crée une nouvelle sous-branche (ex. une nouvelle casquette)."""
    if parent not in ONTOLOGIE["branches"]:
        sys.exit(f"Branche parente inconnue : {parent!r}")
    safe = nom.lower().replace(" ", "-")
    chemin = workspace / parent / safe
    chemin.mkdir(parents=True, exist_ok=True)
    print(f"Sous-branche créée : {chemin}")


def db_load() -> dict:
    """Lit la base ~/db/workspace.json (retourne {} si absente ou illisible)."""
    if DB_FILE.exists():
        try:
            return json.loads(DB_FILE.read_text(encoding="utf-8"))
        except (json.JSONDecodeError, OSError) as e:
            # Fichier corrompu (crash mid-write ancien) : on le préserve.
            corrompu = DB_FILE.with_suffix(".json.corrompu")
            try:
                DB_FILE.replace(corrompu)
            except OSError:
                pass
            print(f"  avertissement : base illisible ({e}), sauvegardée dans "
                  f"{corrompu.name}, base repartie à vide.", file=sys.stderr)
    return {}


class db_lock:
    """Verrou exclusif sur ~/db/.lock (contexte) : couvre le cycle
    lecture-modification-écriture pour éviter les mises à jour perdues."""

    def __enter__(self):
        DB_DIR.mkdir(parents=True, exist_ok=True)
        self._f = open(DB_DIR / ".lock", "w")
        fcntl.flock(self._f, fcntl.LOCK_EX)
        return self

    def __exit__(self, *exc):
        fcntl.flock(self._f, fcntl.LOCK_UN)
        self._f.close()
        return False


def db_save(data: dict) -> None:
    """Écrit la base ~/db/workspace.json de façon atomique (os.replace).

    json.dump stream sur le fichier : évite de materialiser une chaîne de
    plusieurs centaines de Mo en RAM (OOM hôte sinon)."""
    DB_DIR.mkdir(parents=True, exist_ok=True)
    tmp = DB_FILE.with_suffix(".json.tmp")
    with open(tmp, "w", encoding="utf-8") as f:
        json.dump(data, f, indent=2, ensure_ascii=False)
    os.replace(tmp, DB_FILE)


def db_write(branche: str, titre: str, contenu: str) -> None:
    """Écrit une entrée dans la base /db, indexée par branche et horodatage."""
    if branche not in ONTOLOGIE["branches"]:
        sys.exit(f"Branche inconnue : {branche!r}. "
                 f"Branches valides : {', '.join(ONTOLOGIE['branches'])}")
    with db_lock():
        data = db_load()
        cle = datetime.now(timezone.utc).strftime("%Y%m%dT%H%M%S%f")
        data.setdefault(branche, {})[cle] = {"titre": titre, "contenu": contenu}
        db_save(data)
    print(f"Écrit dans {DB_FILE} : [{branche}] {cle} = {titre!r}")


def db_read(branche: str | None = None) -> None:
    """Lit la base /db (tout ou une seule branche) et l'affiche."""
    data = db_load()
    if not data:
        print(f"Base vide ou absente : {DB_FILE}")
        return
    if branche:
        entrees = data.get(branche, {})
        print(f"[{branche}] {len(entrees)} entrée(s) :")
        for cle, e in sorted(entrees.items()):
            print(f"  {cle} — {e['titre']}\n    {e['contenu']}")
    else:
        for b, entrees in data.items():
            print(f"[{b}] {len(entrees)} entrée(s)")


class _ExtracteurTexte(HTMLParser):
    """Extrait le texte brut d'une page HTML (ignore scripts/styles)."""

    def __init__(self) -> None:
        super().__init__()
        self._morceaux: list[str] = []
        self._ignorer = 0

    def handle_starttag(self, tag: str, attrs) -> None:
        if tag in ("script", "style"):
            self._ignorer += 1

    def handle_endtag(self, tag: str) -> None:
        if tag in ("script", "style") and self._ignorer > 0:
            self._ignorer -= 1

    def handle_data(self, data: str) -> None:
        if self._ignorer == 0:
            self._morceaux.append(data)

    def texte(self) -> str:
        return re.sub(r"\s+", " ", " ".join(self._morceaux)).strip()


def fetch_url(url: str, max_caracteres: int = 20000) -> str:
    """Télécharge une URL http(s) et retourne son contenu textuel (HTML débruité)."""
    if not re.match(r"^https?://", url, re.IGNORECASE):
        raise ValueError(
            f"schéma refusé (http/https uniquement) : {url!r}"
        )
    requete = urllib.request.Request(
        url, headers={"User-Agent": "launch_inference/1.0 (+workspace local)"}
    )
    with urllib.request.urlopen(requete, timeout=30) as reponse:
        brut = reponse.read().decode("utf-8", errors="replace")
    if brut.lstrip()[:15].lower().startswith("<!doctype") or "<html" in brut.lower()[:500]:
        extracteur = _ExtracteurTexte()
        extracteur.feed(brut)
        texte = extracteur.texte()
    else:
        texte = brut
    return texte[:max_caracteres]


def url_add(url: str, branche: str = "contexte") -> None:
    """Charge une URL et la stocke dans la base /db avec sa source."""
    if branche not in ONTOLOGIE["branches"]:
        sys.exit(f"Branche inconnue : {branche!r}")
    try:
        contenu = fetch_url(url)
    except Exception as e:
        sys.exit(f"Échec du chargement de {url} : {e}")
    with db_lock():
        data = db_load()
        cle = datetime.now(timezone.utc).strftime("%Y%m%dT%H%M%S%f")
        data.setdefault(branche, {})[cle] = {
            "titre": url,
            "type": "url",
            "url": url,
            "contenu": contenu,
        }
        db_save(data)
    note(branche, f"source_{cle}", f"Source : {url}\n\n{contenu[:2000]}")
    print(f"URL chargée dans {DB_FILE} et dans le workspace : {url} "
          f"({len(contenu)} caractères)")


def auto_ingest(fichier_urls: Path = DB_DIR / "urls.txt") -> None:
    """Ingère automatiquement toutes les URL listées dans ~/db/urls.txt.

    Format du fichier : une URL par ligne, « # » pour les commentaires,
    « url|branche » pour choisir la branche (contexte par défaut).

    Le contenu de chaque page est stocké dans la base /db : le LLM le
    recharge ensuite automatiquement comme contexte à chaque inférence.
    """
    if not fichier_urls.exists():
        sys.exit(f"Fichier d'URL introuvable : {fichier_urls}\n"
                 f"Créez-le avec une URL par ligne.")
    ok = echecs = 0
    for ligne in fichier_urls.read_text(encoding="utf-8").splitlines():
        ligne = ligne.strip()
        if not ligne or ligne.startswith("#"):
            continue
        if "|" in ligne:
            url, branche = ligne.split("|", 1)
            url, branche = url.strip(), branche.strip()
        else:
            url, branche = ligne, "contexte"
        try:
            url_add(url, branche)
            ok += 1
        except (Exception, SystemExit) as e:  # réseau, parsing, SystemExit
            print(f"  échec : {url} : {e}")
            echecs += 1
    print(f"Auto-ingestion terminée : {ok} URL chargées, {echecs} échec(s).")


def _slug(nom: str) -> str:
    return re.sub(r"[^a-z0-9]+", "-", nom.lower()).strip("-") or "sans-nom"


def cmd_inbox(texte: str | None) -> None:
    """Capture GTD : ajoute un élément dans la boîte de réception."""
    if texte is None:
        dossier = WORKSPACE / "inbox"
        if not dossier.exists():
            print("Boîte de réception vide (workspace non initialisé).")
            return
        items = sorted(dossier.glob("*.md"))
        print(f"Boîte de réception ({len(items)} élément(s) à traiter) :")
        for i in items:
            print(f"  - {i.name}")
        return
    horodatage = datetime.now(timezone.utc).strftime("%Y%m%dT%H%M%S%f")
    chemin = WORKSPACE / "inbox" / f"{horodatage}.md"
    chemin.parent.mkdir(parents=True, exist_ok=True)
    chemin.write_text(
        f"# {texte}\n\n- capturé le : {horodatage}\n- statut : à traiter\n",
        encoding="utf-8",
    )
    data = db_load()
    data.setdefault("inbox", {})[horodatage] = {"titre": texte, "contenu": ""}
    db_save(data)
    print(f"Capturé dans l'inbox : {chemin}")


def cmd_projet(nom: str, description: str) -> None:
    """Crée un projet GTD : résultat attendu + prochaine action vierge."""
    slug = _slug(nom)
    dossier = WORKSPACE / "projets" / slug
    dossier.mkdir(parents=True, exist_ok=True)
    (dossier / "README.md").write_text(
        f"# Projet : {nom}\n\n## Résultat attendu\n{description}\n\n"
        "## Prochaine action\n- \n\n## Notes\n- \n",
        encoding="utf-8",
    )
    data = db_load()
    cle = datetime.now(timezone.utc).strftime("%Y%m%dT%H%M%S")
    data.setdefault("projets", {})[cle] = {
        "titre": nom, "contenu": description, "dossier": str(dossier),
    }
    db_save(data)
    print(f"Projet créé : {dossier}")


def cmd_casquette(nom: str, description: str) -> None:
    """Crée une casquette (contexte GTD) : un rôle avec ses responsabilités."""
    slug = _slug(nom)
    dossier = WORKSPACE / "casquettes" / slug
    dossier.mkdir(parents=True, exist_ok=True)
    (dossier / "README.md").write_text(
        f"# Casquette : {nom}\n\n## Responsabilités\n{description}\n\n## Notes\n- \n",
        encoding="utf-8",
    )
    data = db_load()
    cle = datetime.now(timezone.utc).strftime("%Y%m%dT%H%M%S")
    data.setdefault("casquettes", {})[cle] = {
        "titre": nom, "contenu": description, "dossier": str(dossier),
    }
    db_save(data)
    print(f"Casquette créée : {dossier}")


def install_cron(frequence: str = "0 * * * *") -> None:
    """Planifie l'ingestion automatique (commande auto) via crontab."""
    script = Path(__file__).resolve()
    ligne = (f"{frequence} cd {Path.home()} && python3 {script} auto "
             f">> {DB_DIR}/auto.log 2>&1")
    try:
        actuel = subprocess.run(
            ["crontab", "-l"], capture_output=True, text=True
        ).stdout
    except FileNotFoundError:
        sys.exit("crontab n'est pas disponible sur ce système.")
    if "launch_inference.py auto" in actuel:
        print("La tâche cron est déjà installée :")
        for l in actuel.splitlines():
            if "launch_inference.py auto" in l:
                print(f"  {l}")
        return
    subprocess.run(["crontab", "-"], input=actuel + ligne + "\n",
                   text=True, check=True)
    print(f"Tâche cron installée : {ligne}")


def usage() -> None:
    print(__doc__)


def main(argv: list[str]) -> None:
    if len(argv) < 2:
        usage()
        return
    cmd = argv[1]
    if cmd in ("help", "/help", "-h", "--help"):
        usage()
        return
    if cmd == "init":
        init()
    elif cmd == "note" and len(argv) >= 5:
        note(argv[2], argv[3], " ".join(argv[4:]))
    elif cmd == "list":
        list_notes()
    elif cmd == "branche" and len(argv) >= 3:
        parent = argv[3] if len(argv) > 4 else "casquettes"
        branche(argv[2], parent)
    elif cmd == "db" and len(argv) >= 3 and argv[2] == "put" and len(argv) >= 6:
        db_write(argv[3], argv[4], " ".join(argv[5:]))
    elif cmd == "db" and len(argv) >= 3 and argv[2] == "get":
        db_read(argv[3] if len(argv) > 3 else None)
    elif cmd == "url" and len(argv) >= 3:
        url_add(argv[2], argv[3] if len(argv) > 3 else "contexte")
    elif cmd == "auto":
        auto_ingest()
    elif cmd == "install-cron":
        install_cron(argv[2] if len(argv) > 2 else "0 * * * *")
    elif cmd == "inbox" and len(argv) >= 3:
        cmd_inbox(" ".join(argv[3:]) if argv[2] != "list" else None)
    elif cmd == "projet" and len(argv) >= 4:
        cmd_projet(argv[2], " ".join(argv[3:]))
    elif cmd == "casquette" and len(argv) >= 4:
        cmd_casquette(argv[2], " ".join(argv[3:]))
    else:
        usage()


if __name__ == "__main__":
    main(sys.argv)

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
    python3 launch_inference.py instances             # liste les instances multi-tâches

Multi-tâches (plusieurs instances par utilisateur) :
    python3 launch_inference.py --instance projet-x init
    python3 launch_inference.py -i projet-x note contexte "titre" "contenu..."
    python3 launch_inference.py --instance projet-x db put contexte "titre" "contenu..."
    python3 launch_inference.py --instance projet-x install-cron
    LAUNCH_INFERENCE_INSTANCE=projet-x python3 launch_inference.py auto

Sans --instance, l'instance par défaut (~/workspace + ~/db) est utilisée,
comme avant. Chaque instance nommée « foo » dispose de son propre workspace
(~/.launch_inference/foo/workspace), de sa propre base /db
(~/.launch_inference/foo/db, verrou ~/.launch_inference/foo/db/.lock) et de
sa propre tâche cron : plusieurs instances tournent en parallèle sans
interférer.
"""

import fcntl
import ipaddress
import json
import os
import re
import socket
import subprocess
import sys
import urllib.parse
import urllib.request
from datetime import datetime, timezone
from html.parser import HTMLParser
from pathlib import Path

WORKSPACE = Path.home() / "workspace"
DB_DIR = Path.home() / "db"          # workspace database (~/db)
DB_FILE = DB_DIR / "workspace.json"
INSTANCE_ROOT = Path.home() / ".launch_inference"  # named multi-task instances
INSTANCE: str | None = None           # active instance (None = default instance)


def _slug_instance(nom: str) -> str:
    """Normalise un nom d'instance en slug sûr (minuscule, [a-z0-9-])."""
    slug = re.sub(r"[^a-z0-9]+", "-", nom.lower()).strip("-")
    if not slug or slug in (".", ".."):
        sys.exit(f"Nom d'instance invalide : {nom!r}")
    return slug


def configure_instance(nom: str | None) -> None:
    """Sélectionne l'instance (workspace + base /db) utilisée par la commande.

    Sans nom (défaut) : ~/workspace et ~/db, comportement historique.
    Instance nommée « foo » : ~/.launch_inference/foo/workspace et
    ~/.launch_inference/foo/db. Plusieurs instances peuvent donc tourner
    en parallèle chez le même utilisateur, chacune avec son propre
    verrou ~/…/db/.lock et sa propre tâche cron.
    """
    global WORKSPACE, DB_DIR, DB_FILE, INSTANCE
    INSTANCE = _slug_instance(nom) if nom else None
    if INSTANCE is None:
        WORKSPACE = Path.home() / "workspace"
        DB_DIR = Path.home() / "db"
    else:
        racine = INSTANCE_ROOT / INSTANCE
        WORKSPACE = racine / "workspace"
        DB_DIR = racine / "db"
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


def init(workspace: Path | None = None) -> None:
    """Crée l'arborescence complète du workspace et le manifeste ontologique."""
    workspace = workspace or WORKSPACE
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


def note(branche: str, titre: str, contenu: str, workspace: Path | None = None) -> None:
    """Ajoute une note de contexte dans une branche du workspace."""
    workspace = workspace or WORKSPACE
    if branche not in ONTOLOGIE["branches"]:
        sys.exit(f"Branche inconnue : {branche!r}. "
                 f"Branches valides : {', '.join(ONTOLOGIE['branches'])}")
    dossier = workspace / branche
    dossier.mkdir(parents=True, exist_ok=True)
    horodatage = datetime.now(timezone.utc).strftime("%Y%m%dT%H%M%S")
    # Strict slug for the file name ([a-z0-9-] only): a title containing
    # '/', '..' or any other special char must not escape the branch dir.
    slug = re.sub(r"[^a-z0-9-]+", "-", titre.lower()).strip("-")
    if not re.fullmatch(r"[a-z0-9-]+", slug):
        sys.exit(f"Titre invalide : {titre!r} (slug attendu : [a-z0-9-])")
    nom_fichier = f"{horodatage}_{slug}.md"
    chemin = dossier / nom_fichier
    corps = f"# {titre}\n\n- branche : {branche}\n- date : {horodatage}\n\n{contenu}\n"
    chemin.write_text(corps, encoding="utf-8")
    print(f"Note enregistrée : {chemin}")


def list_notes(workspace: Path | None = None) -> None:
    """Liste toutes les notes de contexte du workspace."""
    workspace = workspace or WORKSPACE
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


def branche(nom: str, parent: str = "casquettes", workspace: Path | None = None) -> None:
    """Crée une nouvelle sous-branche (ex. une nouvelle casquette)."""
    workspace = workspace or WORKSPACE
    if parent not in ONTOLOGIE["branches"]:
        sys.exit(f"Branche parente inconnue : {parent!r}")
    # Strict slug ([a-z0-9-] only, no '.', no '/'): the name becomes a
    # directory under the workspace and must not traverse out of it.
    safe = nom.lower().replace(" ", "-")
    if not re.fullmatch(r"[a-z0-9-]+", safe):
        sys.exit(f"Nom de sous-branche invalide : {nom!r} "
                 f"(caractères autorisés : [a-z0-9-])")
    chemin = workspace / parent / safe
    chemin.mkdir(parents=True, exist_ok=True)
    print(f"Sous-branche créée : {chemin}")


def db_load() -> dict:
    """Lit la base ~/db/workspace.json (retourne {} si absente ou illisible)."""
    if DB_FILE.exists():
        try:
            return json.loads(DB_FILE.read_text(encoding="utf-8"))
        except (json.JSONDecodeError, OSError) as e:
            # Corrupt file (old mid-write crash) : we preserve it.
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
            if not isinstance(e, dict):
                print(f"  {cle} — (entrée non structurée, ignorée)")
                continue
            print(f"  {cle} — {e.get('titre', '?')}\n    {e.get('contenu', '')}")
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


# SSRF: the URL may be fetched by `auto` from ~/db/urls.txt, so the
# resolved host must never be a loopback, link-local (cloud metadata
# 169.254.169.254) or unspecified address.
_BLOCKED_NETS = tuple(ipaddress.ip_network(n) for n in (
    "127.0.0.0/8",      # loopback IPv4
    "169.254.0.0/16",   # link-local IPv4 (incl. 169.254.169.254 metadata)
    "0.0.0.0/8",        # "this host" / unspecified IPv4
    "::1/128",          # loopback IPv6
    "::/128",           # unspecified IPv6
))


def _reject_ssrf_targets(url: str) -> None:
    """Refuse URLs whose host resolves to a blocked address (SSRF to
    localhost / link-local metadata).  EVERY resolved address is
    checked, so a name mixing a public and a private address is refused
    too (and DNS rebinding to a blocked address is caught at fetch time)."""
    host = urllib.parse.urlparse(url).hostname or ""
    if not host:
        raise ValueError(f"URL sans hôte : {url!r}")
    try:
        infos = socket.getaddrinfo(host, None)
    except socket.gaierror as e:
        raise ValueError(f"hôte illisible : {host!r} ({e})")
    for info in infos:
        addr = ipaddress.ip_address(info[4][0])
        for net in _BLOCKED_NETS:
            if addr in net:
                raise ValueError(
                    f"adresse bloquée (boucle/lien-local/métadonnées) : "
                    f"{addr} pour {host!r}"
                )


def fetch_url(url: str, max_caracteres: int = 20000) -> str:
    """Télécharge une URL http(s) et retourne son contenu textuel (HTML débruité)."""
    if not re.match(r"^https?://", url, re.IGNORECASE):
        raise ValueError(
            f"schéma refusé (http/https uniquement) : {url!r}"
        )
    _reject_ssrf_targets(url)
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


def auto_ingest(fichier_urls: Path | None = None) -> None:
    """Ingère automatiquement toutes les URL listées dans <db>/urls.txt.

    Format du fichier : une URL par ligne, « # » pour les commentaires,
    « url|branche » pour choisir la branche (contexte par défaut).

    Le contenu de chaque page est stocké dans la base /db : le LLM le
    recharge ensuite automatiquement comme contexte à chaque inférence.
    """
    fichier_urls = fichier_urls or DB_DIR / "urls.txt"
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
        except (Exception, SystemExit) as e:  # network, parsing, SystemExit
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
    with db_lock():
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
    with db_lock():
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
    with db_lock():
        data = db_load()
        cle = datetime.now(timezone.utc).strftime("%Y%m%dT%H%M%S")
        data.setdefault("casquettes", {})[cle] = {
            "titre": nom, "contenu": description, "dossier": str(dossier),
        }
        db_save(data)
    print(f"Casquette créée : {dossier}")


def list_instances() -> None:
    """Liste les instances connues : l'instance par défaut + les instances nommées."""
    print("Instance par défaut : ~/workspace + ~/db")
    if INSTANCE_ROOT.exists():
        for d in sorted(INSTANCE_ROOT.iterdir()):
            if d.is_dir():
                print(f"  - {d.name}  ({d / 'workspace'} + {d / 'db'})")


# A cron schedule is interpolated verbatim into the crontab line below:
# accept ONLY the classic 5-field form (minute hour day month weekday)
# with the characters cron itself allows (* digits , - /) — anything
# else (newline, ';', '$', spaces inside a field...) is rejected, so no
# shell/crontab injection is possible.
_CRON_RE = re.compile(r"[\*0-9,/\-]+( [\*0-9,/\-]+){4}")


def install_cron(frequence: str = "0 * * * *") -> None:
    """Planifie l'ingestion automatique (commande auto) via crontab.

    Une tâche cron par instance : la ligne contient « --instance <nom> »
    pour une instance nommée, et logue dans le db/ de cette instance.
    """
    if not _CRON_RE.fullmatch(frequence.strip()):
        sys.exit("Format cron invalide : 5 champs « min heure jour mois "
                 "semaine » attendu, caractères autorisés : * 0-9 , - / "
                 f"(reçu : {frequence!r})")
    frequence = frequence.strip()
    script = Path(__file__).resolve()
    opt = f" --instance {INSTANCE}" if INSTANCE else ""
    marqueur = f"launch_inference.py{opt} auto"
    ligne = (f"{frequence} cd {Path.home()} && python3 {script}{opt} auto "
             f">> {DB_DIR}/auto.log 2>&1")
    try:
        actuel = subprocess.run(
            ["crontab", "-l"], capture_output=True, text=True
        ).stdout
    except FileNotFoundError:
        sys.exit("crontab n'est pas disponible sur ce système.")
    if marqueur in actuel:
        print(f"La tâche cron de l'instance {INSTANCE or 'par défaut'} est déjà installée :")
        for l in actuel.splitlines():
            if marqueur in l:
                print(f"  {l}")
        return
    subprocess.run(["crontab", "-"], input=actuel + ligne + "\n",
                   text=True, check=True)
    print(f"Tâche cron installée : {ligne}")


def usage() -> None:
    print(__doc__)


def main(argv: list[str]) -> None:
    args = list(argv)
    # Global option : --instance <name> (or -i <name>, or env var
    # LAUNCH_INFERENCE_INSTANCE). May appear before the command.
    nom = os.environ.get("LAUNCH_INFERENCE_INSTANCE")
    for opt in ("--instance", "-i"):
        if opt in args:
            i = args.index(opt)
            if i + 1 >= len(args):
                sys.exit(f"{opt} attend un nom d'instance")
            nom = args[i + 1]
            del args[i:i + 2]
            break
    configure_instance(nom)
    if len(args) < 2:
        usage()
        return
    cmd = args[1]
    if cmd in ("help", "/help", "-h", "--help"):
        usage()
        return
    if cmd == "init":
        init()
    elif cmd == "instances":
        list_instances()
    elif cmd == "note" and len(args) >= 5:
        note(args[2], args[3], " ".join(args[4:]))
    elif cmd == "list":
        list_notes()
    elif cmd == "branche" and len(args) >= 3:
        parent = args[3] if len(args) > 4 else "casquettes"
        branche(args[2], parent)
    elif cmd == "db" and len(args) >= 3 and args[2] == "put" and len(args) >= 6:
        db_write(args[3], args[4], " ".join(args[5:]))
    elif cmd == "db" and len(args) >= 3 and args[2] == "get":
        db_read(args[3] if len(args) > 3 else None)
    elif cmd == "url" and len(args) >= 3:
        url_add(args[2], args[3] if len(args) > 3 else "contexte")
    elif cmd == "auto":
        auto_ingest()
    elif cmd == "install-cron":
        install_cron(args[2] if len(args) > 2 else "0 * * * *")
    elif cmd == "inbox" and len(args) >= 3:
        cmd_inbox(" ".join(args[3:]) if args[2] != "list" else None)
    elif cmd == "projet" and len(args) >= 4:
        cmd_projet(args[2], " ".join(args[3:]))
    elif cmd == "casquette" and len(args) >= 4:
        cmd_casquette(args[2], " ".join(args[3:]))
    else:
        usage()


if __name__ == "__main__":
    main(sys.argv)

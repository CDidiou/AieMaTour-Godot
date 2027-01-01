#!/usr/bin/env python3
"""Lance les tests d'intégration du client, sur cette machine comme dans la CI.

    python tests/run_integration.py --godot chemin/vers/godot

Les dépôts « aiematour » et « AieMaTour-Players » sont cherchés à côté de celui-ci
(sinon : --serveur et --joueurs). Les clés, la configuration et les préférences
utilisées sont temporaires : votre installation n'est pas modifiée.
Arrêtez d'abord vos serveurs : les ports 8765, 8767 et 8780 doivent être libres.
"""

from __future__ import annotations

import argparse
import contextlib
import filecmp
import os
import shutil
import socket
import subprocess
import sys
import tempfile
import time
from pathlib import Path

CLIENT = Path(__file__).resolve().parent.parent
INTEGRATION = CLIENT / "tests" / "integration"
PORTS = (8765, 8767, 8780)
DELAI_DEMARRAGE_S = 30
DELAI_TEST_S = 120


class Echec(Exception):
    pass


def arguments() -> argparse.Namespace:
    analyseur = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    analyseur.add_argument("--godot", default=os.environ.get("GODOT", "godot"))
    analyseur.add_argument("--serveur", type=Path, default=CLIENT.parent / "aiematour")
    analyseur.add_argument(
        "--joueurs", type=Path, default=CLIENT.parent / "AieMaTour-Players"
    )
    return analyseur.parse_args()


def python_du_depot(depot: Path) -> str:
    """Le Python de l'environnement « .venv » du dépôt, créé au besoin par uv."""
    if not (depot / "pyproject.toml").is_file():
        raise Echec(f"Dépôt introuvable : {depot}")
    relatif = "Scripts/python.exe" if os.name == "nt" else "bin/python"
    python = depot / ".venv" / relatif
    if not python.is_file():
        if shutil.which("uv") is None:
            raise Echec(f"Pas d'environnement dans {depot} : lancez « uv sync ».")
        subprocess.run(["uv", "sync", "--frozen"], cwd=depot, check=True)
    return str(python)


def differences(reference: Path, copie: Path) -> list[str]:
    """Fichiers de contrat différents (les fins de ligne ne comptent pas)."""
    if reference.is_dir():
        comparaison = filecmp.dircmp(reference, copie)
        noms = set(comparaison.left_list) | set(comparaison.right_list)
        return [d for n in sorted(noms) for d in differences(reference / n, copie / n)]
    if (
        reference.is_file()
        and copie.is_file()
        and reference.read_bytes().splitlines() == copie.read_bytes().splitlines()
    ):
        return []
    return [str(copie.relative_to(CLIENT))]


def verifier_contrats(serveur: Path) -> None:
    ecarts = [
        ecart
        for nom in ("constantes.json", "ressources.json", "catalogue.json", "examples")
        for ecart in differences(serveur / "contracts" / nom, CLIENT / "contracts" / nom)
    ]
    if ecarts:
        raise Echec("Contrats différents de ceux du serveur : " + ", ".join(ecarts))


def ouvert(port: int) -> bool:
    with socket.socket() as essai:
        essai.settimeout(1)
        return essai.connect_ex(("127.0.0.1", port)) == 0


@contextlib.contextmanager
def en_fond(nom: str, commande: list[str], port: int, dossier: Path, env: dict):
    """Démarre un serveur, attend son port, et l'arrête à la sortie du bloc."""
    journal = dossier / f"{nom}.log"
    with journal.open("w", encoding="utf-8") as sortie:
        processus = subprocess.Popen(
            commande, cwd=dossier, env=env, stdout=sortie, stderr=subprocess.STDOUT
        )
        try:
            limite = time.monotonic() + DELAI_DEMARRAGE_S
            while not ouvert(port):
                if processus.poll() is not None or time.monotonic() > limite:
                    raise Echec(f"{nom} n'a pas démarré")
                time.sleep(0.25)
            yield
        except Echec:
            sortie.flush()
            texte = journal.read_text(encoding="utf-8", errors="replace")
            print(f"--- journal de {nom} ---\n{texte}", flush=True)
            raise
        finally:
            processus.terminate()
            processus.wait(timeout=10)


def lancer(nom: str, commande: list[str], dossier: Path, env: dict) -> None:
    print(f"\n=== {nom} ===", flush=True)
    try:
        resultat = subprocess.run(
            commande,
            cwd=dossier,
            env=env,
            capture_output=True,
            text=True,
            encoding="utf-8",
            errors="replace",
            timeout=DELAI_TEST_S,
        )
    except subprocess.TimeoutExpired:
        raise Echec(f"{nom} : toujours en cours après {DELAI_TEST_S} s") from None
    sortie = resultat.stdout + resultat.stderr
    print(sortie, flush=True)
    # Une erreur de script ne donne pas toujours un code de sortie non nul.
    if resultat.returncode != 0 or "SCRIPT ERROR" in sortie:
        raise Echec(f"{nom} a échoué")


def tester(args: argparse.Namespace, temporaire: Path) -> None:
    serveur, joueurs = args.serveur.resolve(), args.joueurs.resolve()
    godot = shutil.which(args.godot)
    if godot is None:
        raise Echec("Godot introuvable : --godot ou variable GODOT.")
    occupes = [port for port in PORTS if ouvert(port)]
    if occupes:
        raise Echec(f"Ports occupés (un serveur tourne déjà ?) : {occupes}")
    verifier_contrats(serveur)
    python_serveur = python_du_depot(serveur)
    python_joueurs = python_du_depot(joueurs)

    env = {
        **os.environ,
        "PYTHONPATH": str(serveur / "src"),
        "PYTHONUTF8": "1",
        "AIEMATOUR_PLAYER_KEYS_DIR": str(temporaire / "cles_publiques"),
        # Préférences de Godot (« user:// ») isolées : Windows puis Linux.
        "APPDATA": str(temporaire / "preferences"),
        "XDG_DATA_HOME": str(temporaire / "preferences"),
        "NO_PROXY": "127.0.0.1,localhost",
    }
    env.pop("AIEMATOUR_ACCESS_CODE", None)
    env_joueurs = {k: v for k, v in env.items() if k != "PYTHONPATH"}

    def jeu(nom: str, script: str) -> None:
        commande = [godot, "--headless", "--path", str(CLIENT), "--script", script]
        lancer(nom, commande, temporaire, env)

    lancer(
        "Import du projet",
        [godot, "--headless", "--editor", "--path", str(CLIENT), "--quit"],
        temporaire,
        env,
    )
    players = [python_joueurs, "-m", "aiematour_joueurs", "--config",
               str(INTEGRATION / "joueurs_test.yaml")]
    lancer("Clés de test", [*players, "generer-cle"], temporaire, env_joueurs)
    lancer(
        "Compte de test",
        [*players, "compte", "ajouter", "alice", "--pseudo", "Alice"],
        temporaire,
        {**env_joueurs, "AIEMATOUR_MOT_DE_PASSE": "mot-de-passe-de-test"},
    )

    lancer(
        "Code d'invitation",
        [*players, "inscription", "code", "code-de-test"],
        temporaire,
        env_joueurs,
    )

    lancer(
        "Publication d'un thème",
        [*players, "theme", "publier", "tests", str(joueurs / "themes" / "medieval")],
        temporaire,
        env_joueurs,
    )

    # Les références du Mode amusant, sauf une : le personnage garde l'image du thème.
    famille = temporaire / "portraits_de_test"
    famille.mkdir()
    for image in (joueurs / "portraits" / "references").glob("portrait_*.png"):
        if image.stem != "portrait_mage":
            shutil.copy(image, famille)
    lancer(
        "Publication des portraits",
        [*players, "portraits", "publier", "tests", str(famille)],
        temporaire,
        env_joueurs,
    )

    # « Mon selfie » : une majeure et un mineur ; le portrait proposé diffère de
    # l'image publiée à la main.
    for nom, naissance in (("zoe", "1990-05-04"), ("tom", "2020-01-01")):
        lancer(
            f"Compte {nom}",
            [*players, "compte", "ajouter", nom, "--naissance", naissance],
            temporaire,
            {**env_joueurs, "AIEMATOUR_MOT_DE_PASSE": "mot-de-passe-de-test"},
        )
    tires = temporaire / "portraits_de_zoe"
    tires.mkdir()
    shutil.copy(
        joueurs / "portraits" / "references" / "portrait_ninja.png",
        tires / "golem.png",
    )

    with en_fond("joueurs", players, 8780, temporaire, env_joueurs):
        fixture = [python_serveur, str(INTEGRATION / "server_fixture.py")]
        with en_fond("serveur-rapide", fixture, 8767, temporaire, env):
            jeu("Solo", "res://tests/integration/solo_server.gd")
        lancer(
            "Issues de match (moteur Python)",
            [python_serveur, str(INTEGRATION / "engine_match_outcomes.py")],
            temporaire,
            env,
        )
        jeu("Écrans de fin", "res://tests/ui/endings_headless.gd")
        normal = [python_serveur, "-m", "aiematour.server", "--config",
                  str(INTEGRATION / "serveur_test.yaml")]
        # Un serveur neuf pour chaque parcours.
        for nom in ("connexion_unique", "spectateur", "compte", "themes", "amusant"):
            with en_fond(f"serveur-{nom}", normal, 8765, temporaire, env):
                jeu(nom, f"res://tests/integration/{nom}.gd")

        # Entre deux passages, l'administrateur fait sa part.
        for etape, ensuite in (
            ("envoi", ["portraits", "proposer", "zoe", str(tires)]),
            ("accord", ["portraits", "representant", "tests", "golem", "zoe"]),
            ("effacement", None),
        ):
            with en_fond(f"serveur-selfie-{etape}", normal, 8765, temporaire, env):
                commande = [godot, "--headless", "--path", str(CLIENT), "--script",
                            "res://tests/integration/selfie.gd", "--", etape]
                lancer(f"selfie : {etape}", commande, temporaire, env)
            if ensuite:
                lancer(
                    f"Administrateur : {ensuite[1]}",
                    [*players, *ensuite],
                    temporaire,
                    env_joueurs,
                )


def main() -> int:
    # La console Windows ne sait pas toujours afficher les accents et les emojis.
    for flux in (sys.stdout, sys.stderr):
        flux.reconfigure(errors="replace")
    args = arguments()
    try:
        with tempfile.TemporaryDirectory(ignore_cleanup_errors=True) as temporaire:
            tester(args, Path(temporaire))
    except (Echec, subprocess.CalledProcessError) as erreur:
        print(f"\nÉCHEC : {erreur}", file=sys.stderr)
        return 1
    print("\nTous les tests d'intégration ont réussi.")
    return 0


if __name__ == "__main__":
    sys.exit(main())

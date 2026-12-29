"""Serveur WebSocket de test avec une partie solo courte et déterministe.

Le serveur reste le vrai ServeurWebSocket. Seuls les paramètres du moteur
sont adaptés pour que le Golem du client atteigne rapidement la tour adverse.
"""
from __future__ import annotations

import asyncio
from pathlib import Path

from aiematour.common.camp import Camp
from aiematour.server.engine.parameters import ParametresCamp
from aiematour.server.engine.rules import Partie, Regles
from aiematour.server.game_manager import GestionnaireParties
from aiematour.server.reseau.tickets import VerificateurTickets, charger_cles
from aiematour.server.websocket_server import ServeurWebSocket


FAST_RULES = Regles(
    camp_a=ParametresCamp(
        energie_initiale=10,
        energie_par_seconde=0,
        pv_tour=60,
        degats_tour=0,
        multiplicateur_vitesse=10,
    ),
    camp_b=ParametresCamp(
        energie_initiale=10,
        energie_par_seconde=0,
        pv_tour=60,
        degats_tour=0,
    ),
    nombre_tours=1,
    portee_tour=0,
    recharge_tour=0.05,
    recharge_attaque=0.05,
)


class FastMatchManager(GestionnaireParties):
    def creer(self, difficulte: str = "normal", *, regles=None, seed=None,
              cheat_mode=None, joueur_id=None):
        session = super().creer(
            difficulte, regles=FAST_RULES, seed=20261223,
            cheat_mode=False, joueur_id=joueur_id,
        )
        # Le scénario est piloté par le joueur : pas d'IA côté B.
        with session.verrou:
            session.partie = Partie(regles=FAST_RULES, seed=20261223, camps_ia=())
        return session


async def main() -> None:
    server = ServeurWebSocket(
        host="127.0.0.1",
        port=8767,
        parties=FastMatchManager(),
        nom_serveur="AieMaTour-CI-FastMatch",
        # Clés du dossier de lancement, préparé par tests/run_integration.py.
        tickets=VerificateurTickets("tests", charger_cles(Path("cles_publiques"))),
    )
    await server.demarrer()


if __name__ == "__main__":
    asyncio.run(main())

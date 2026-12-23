"""Scénarios déterministes de fin de match sur le vrai moteur Python V3.0.

Les tours sont détruites par la méthode métier Tour.blesser(), puis le moteur
calcule l'issue via Partie.actualiser_etat(). Ce test couvre le calcul des
issues après destruction des tours, sans prétendre simuler un match complet
ni le comportement de déplacement/attaque des unités.
"""
from aiematour.common.camp import Camp
from aiematour.server.engine.parameters import ParametresCamp
from aiematour.server.engine.rules import Partie, Regles


def run_match(*, winner: Camp | None) -> str:
    rules = Regles(
        camp_a=ParametresCamp(pv_tour=100, degats_tour=0),
        camp_b=ParametresCamp(pv_tour=100, degats_tour=0),
        nombre_tours=1,
        portee_tour=0,
    )
    game = Partie(regles=rules, seed=20261223, camps_ia=())
    tower_a = next(t for t in game.tours if t.camp is Camp.A)
    tower_b = next(t for t in game.tours if t.camp is Camp.B)

    # La destruction passe par la méthode métier du modèle Tour.
    if winner in (Camp.A, None):
        tower_b.blesser(tower_b.pv)
    if winner in (Camp.B, None):
        tower_a.blesser(tower_a.pv)

    # Le moteur déduit l'issue de l'état réel des tours.
    game.actualiser_etat()
    assert game.etat == "terminee", f"Le match n'est pas terminé : {winner=}"
    if winner is None:
        assert game.vainqueur is None, f"Attendu égalité, obtenu {game.vainqueur}"
        assert game.issue_pour(Camp.A) == "egalite"
        assert game.issue_pour(Camp.B) == "egalite"
        return "egalite"

    assert game.vainqueur is winner, f"Attendu {winner}, obtenu {game.vainqueur}"
    assert game.issue_pour(winner) == "victoire"
    assert game.issue_pour(winner.adverse) == "defaite"
    return "victoire" if winner is Camp.A else "defaite"


def main() -> None:
    assert run_match(winner=Camp.A) == "victoire"
    print("[engine-match] SUCCÈS : victoire A par destruction de la tour B")
    assert run_match(winner=Camp.B) == "defaite"
    print("[engine-match] SUCCÈS : défaite A par destruction de la tour A")
    assert run_match(winner=None) == "egalite"
    print("[engine-match] SUCCÈS : égalité par destruction simultanée des deux tours")


if __name__ == "__main__":
    main()

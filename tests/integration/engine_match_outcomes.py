"""Scénarios déterministes de fin de match sur le vrai moteur Python V3.0.

Les unités sont placées dans une position de test au contact d'une tour.
Un tick de simulation normal exécute leurs attaques, puis le moteur calcule
l'issue. Aucun état de partie n'est forcé après le début du tick.
"""
from aiematour.common.camp import Camp
from aiematour.common.characters import PAR_NOM
from aiematour.common.terrain import positions_tours
from aiematour.server.engine.parameters import ParametresCamp
from aiematour.server.engine.rules import Partie, Regles


def run_match(*, winner: Camp | None) -> str:
    # Une seule tour par camp et des PV bas pour rendre le test rapide.
    # Les unités infligent leurs dégâts via la vraie routine _agir().
    camp_a = ParametresCamp(pv_tour=1 if winner is Camp.B else 1000, degats_tour=0)
    camp_b = ParametresCamp(pv_tour=1 if winner is Camp.A else 1000, degats_tour=0)
    rules = Regles(
        camp_a=camp_a,
        camp_b=camp_b,
        nombre_tours=1,
        portee_tour=0,
        recharge_attaque=0.01,
        rayon_tour=28,
    )
    game = Partie(regles=rules, seed=20261223, camps_ia=())
    tower_a = next(t for t in game.tours if t.camp is Camp.A)
    tower_b = next(t for t in game.tours if t.camp is Camp.B)

    if winner in (Camp.A, None):
        attacker_a = game._ajouter_soldat(PAR_NOM["Golem"], tower_b.x, tower_b.y + 20, Camp.A)
        attacker_a.recharge = 0
    if winner in (Camp.B, None):
        attacker_b = game._ajouter_soldat(PAR_NOM["Golem"], tower_a.x, tower_a.y - 20, Camp.B)
        attacker_b.recharge = 0

    # Un pas de simulation : attaques, tirs de tours, puis actualiser_etat().
    game.avancer()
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

"""Reconstruit les index de TCM sans interface, pour le Planificateur de tâches."""
import argparse
import importlib.machinery
import importlib.util
import sys
import traceback
from pathlib import Path

RACINE_DONNEES = r"\\10.220.32.4\tftp\TelConfigManager"


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--dataroot', '-DataRoot', default=RACINE_DONNEES)
    ap.add_argument('--forcer', '-Forcer', action='store_true')
    args = ap.parse_args()
    chargeur = importlib.machinery.SourceFileLoader('tcm', str(Path(__file__).resolve().parent / 'TCM.pyw'))
    tcm = importlib.util.module_from_spec(importlib.util.spec_from_loader('tcm', chargeur))
    chargeur.exec_module(tcm)
    racine = Path(args.dataroot)
    if not tcm.test_chemin_accessible(str(racine), 15.0):
        print(f"ÉCHEC : dossier des données inaccessible : {racine}")
        return 1
    data = tcm.Data(racine, tcm.DEFAULT_BASE)
    try:
        bilan = data.index_automatique(args.forcer)
    except Exception as e:
        data.log_action("Index automatique ÉCHEC", str(e))
        data.log_erreur("Index automatique", traceback.format_exc())
        print(f"ÉCHEC : {e}")
        return 1
    data.log_action("Index automatique", bilan)
    print(f"Index reconstruit : {bilan}")
    return 0


if __name__ == '__main__':
    sys.exit(main())

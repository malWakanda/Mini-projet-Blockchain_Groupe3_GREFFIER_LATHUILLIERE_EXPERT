# AG de copropriété : vote par jetons ERC-20

## Fichiers

| Fichier | Contenu |
|---|---|
| `contracts/CoproAdmin.sol` | Admins : `SYNDIC_ROLE`, limite à 3, verrou pendant un vote, référence d'AG |
| `contracts/CoproOwner.sol` | Owner : nomination des admins, pause, module de vote, transfert de propriété |
| `contracts/CoproWhitelist.sol` | Whitelist : copropriétaires, surfaces, émission et destruction des jetons |
| `contracts/CoproVoting.sol` | Vote : résolutions, dépôt des jetons, clôture, restitution (module remplaçable) |
| `contracts/CoproRegistry.sol` | Contrat principal à déployer : assemble les trois premiers, identité de la copropriété |
| `contracts/CoproToken.sol` | Jeton `TANT`, 0 décimale, non cessible, déployé automatiquement |

Héritage : `CoproAdmin` → `CoproOwner` → `CoproWhitelist` → `CoproRegistry`.
Seuls `CoproRegistry` et `CoproVoting` sont à déployer.

## Rôles

| Rôle | Droits |
|---|---|
| Owner | `pause` / `unpause`, `ajouterSyndic` / `retirerSyndic`, `setModuleVote`, `transferOwnership` puis `acceptOwnership` |
| Syndic (3 maximum) | `ajouterCoproprietaire`, `modifierSurface`, `retirerCoproprietaire`, `setReferenceAG`, `ouvrirResolution`, `cloturerResolution` |
| Copropriétaire | `voter` |

## Règles retenues

- **Jetons** : surface (m², entier) au carré. 100 m² donne 10 000 jetons.
- **Majorité (article 25)** : approuvée si `pour * 2 > totalVoix`, où `totalVoix` est le nombre de jetons émis à l'ouverture. Une égalité à 50 % est rejetée.
- **Une seule résolution à la fois**, car le vote bloque tous les jetons du votant.
- **Statuts** : `0` EnCours, `1` Cloturee (restitution incomplète), `2` Approuvee, `3` Rejetee.
- **Choix** : `1` Pour, `2` Contre, `3` Abstention.
- **Restitution** : automatique à la clôture pour 50 votants au plus. Au-delà, appeler `restituerJetons(id, nombre)`.

## Déploiement sur Remix

1. Dans un workspace, importer le dossier `contracts` et le fichier `package.json` (Remix y lit la version d'OpenZeppelin).
2. Onglet *Solidity Compiler* : version `0.8.30`, EVM `cancun`, optimisation activée (200).
3. Onglet *Deploy & Run* : environnement *Remix VM (Cancun)*.
4. Avec le compte 1 (owner), déployer `CoproRegistry` avec, par exemple, `"AA0000000"`, `"1 rue de l'Exemple, Paris"`, `"AG-2026-01"`.
5. Déployer `CoproVoting` avec l'adresse du registre.
6. Sur le registre : `setModuleVote(adresse du CoproVoting)`.
7. Pour voir le jeton : lire `token()` sur le registre, sélectionner `CoproToken`, coller l'adresse dans *At Address*.

Si l'environnement *Cancun* n'est pas proposé, prendre une Remix VM plus récente.

## Scénario de démonstration

| # | Compte | Appel | Résultat attendu |
|---|---|---|---|
| 1 | 1 (owner) | `ajouterSyndic(compte2)` | Syndic nommé |
| 2 | 2 (syndic) | `ajouterCoproprietaire(compte3, 100)` | 10 000 jetons |
| 3 | 2 | `ajouterCoproprietaire(compte4, 60)` | 3 600 jetons |
| 4 | 2 | `ajouterCoproprietaire(compte5, 50)` | 2 500 jetons |
| 5 | 3 | `transfer(compte4, 1)` sur le jeton | **Refusé** : `TransfertInterdit` |
| 6 | 2 | `ouvrirResolution("Ravalement")` | Résolution 1 ouverte |
| 7 | 3 | `voter(1, 1)` | Solde à 0, jetons sur le contrat de vote |
| 8 | 4 | `voter(1, 2)` | Vote contre enregistré |
| 9 | 3 | `voter(1, 1)` | **Refusé** : `DejaVote` |
| 10 | 2 | `cloturerResolution(1)` | Statut `2` Approuvée (10 000 sur 16 100), jetons rendus |
| 11 | tous | `consulterResolution(1)`, `bulletins(1, compte3)` | Résultat et trace du vote |

## Tests automatiques (hors Remix)

```bash
npm install
npm test
```

## Sécurité

- Transferts filtrés dans `_update` : seuls le dépôt et la restitution par le module actif passent.
- `ReentrancyGuard` et état mis à jour avant les transferts.
- Liste, soldes et module figés tant qu'une résolution n'est pas soldée.
- `renounceRole` et `renounceOwnership` désactivés pour éviter un blocage.
- Restitution possible par n'importe qui après clôture, même en pause.

## Limites

- La répartition au carré s'écarte du sujet (« 1 jeton = 1 tantième ») : un logement deux fois plus grand pèse quatre fois plus.
- Le second vote de l'article 25-1 (passerelle) n'est pas géré.
- Les votes sont publics sur la blockchain, liés à l'adresse du wallet.
- Il faut faire confiance à l'owner : il choisit le module de vote, qui peut déplacer les jetons vers lui-même.

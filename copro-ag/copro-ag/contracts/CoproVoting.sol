// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import {CoproRegistry} from "./CoproRegistry.sol";
import {CoproToken} from "./CoproToken.sol";

/**
 * @title CoproVoting
 * @notice Module de vote : resolutions, depot des jetons, cloture a la majorite
 *         de l'article 25 (pour > 50 % de toutes les voix) et restitution.
 */
contract CoproVoting is ReentrancyGuard {
    /// @dev Cloturee = vote termine, restitution des jetons encore incomplete.
    enum Statut { EnCours, Cloturee, Approuvee, Rejetee }
    enum Choix { Aucun, Pour, Contre, Abstention }

    struct Resolution {
        string libelle;
        string referenceAG;
        Statut statut;
        bool approuvee; // resultat fige a la cloture
        uint256 totalVoix; // jetons emis a l'ouverture, base de l'article 25
        uint256 pour;
        uint256 contre;
        uint256 abstention;
        uint256 nombreVotants;
        uint256 nombreRestitues;
    }

    struct Bulletin {
        Choix choix;
        uint256 poids;
    }

    /// @notice Nombre de restitutions faites automatiquement a la cloture.
    uint256 public constant TAILLE_LOT = 50;

    CoproRegistry private immutable _registre;
    CoproToken public immutable token;

    uint256 public nombreResolutions;
    /// @notice Identifiant de la resolution non soldee (0 = aucune).
    uint256 public resolutionActive;

    mapping(uint256 => Resolution) private _resolutions;
    mapping(uint256 => address[]) private _votants;
    /// @notice Trace du vote de chaque coproprietaire, conservee apres restitution.
    mapping(uint256 => mapping(address => Bulletin)) public bulletins;

    event ResolutionOuverte(uint256 indexed id, string libelle, string referenceAG, uint256 totalVoix);
    event VoteExprime(uint256 indexed id, address indexed votant, Choix choix, uint256 poids);
    event ResolutionCloturee(uint256 indexed id, bool approuvee, uint256 pour, uint256 contre, uint256 abstention);
    event JetonsRestitues(uint256 indexed id, address indexed votant, uint256 montant);
    event ResolutionSoldee(uint256 indexed id, Statut statut);

    error NonAutorise(address appelant);
    error SystemeEnPause();
    error ModuleInactif();
    error ResolutionDejaActive(uint256 id);
    error StatutIncorrect(uint256 id);
    error DejaVote(address votant);
    error ChoixInvalide();
    error AucunJeton();
    error LibelleVide();

    modifier onlySyndic() {
        if (!_registre.hasRole(_registre.SYNDIC_ROLE(), msg.sender)) revert NonAutorise(msg.sender);
        _;
    }

    modifier siActif() {
        if (_registre.paused()) revert SystemeEnPause();
        _;
    }

    constructor(address adresseRegistre) {
        _registre = CoproRegistry(adresseRegistre);
        token = CoproRegistry(adresseRegistre).token();
    }

    // ---------------------------------------------------------------- Syndic

    function ouvrirResolution(string calldata libelle) external onlySyndic siActif returns (uint256 id) {
        if (_registre.moduleVote() != address(this)) revert ModuleInactif();
        if (resolutionActive != 0) revert ResolutionDejaActive(resolutionActive);
        if (bytes(libelle).length == 0) revert LibelleVide();
        uint256 total = token.totalSupply();
        if (total == 0) revert AucunJeton();

        id = ++nombreResolutions;
        resolutionActive = id;

        Resolution storage r = _resolutions[id];
        r.libelle = libelle;
        r.referenceAG = _registre.referenceAG();
        r.totalVoix = total;
        // r.statut vaut deja EnCours (valeur 0)

        emit ResolutionOuverte(id, libelle, r.referenceAG, total);
    }

    /// @notice Fige le resultat puis restitue automatiquement un premier lot de jetons.
    function cloturerResolution(uint256 id) external onlySyndic siActif nonReentrant {
        Resolution storage r = _resolutions[id];
        if (id != resolutionActive || id == 0 || r.statut != Statut.EnCours) revert StatutIncorrect(id);

        r.statut = Statut.Cloturee;
        r.approuvee = r.pour * 2 > r.totalVoix;
        emit ResolutionCloturee(id, r.approuvee, r.pour, r.contre, r.abstention);

        _restituer(id, TAILLE_LOT);
    }

    // ---------------------------------------------------------------- Coproprietaire

    /// @notice Vote avec la totalite de ses jetons, qui sont bloques sur ce contrat.
    function voter(uint256 id, Choix choix) external siActif nonReentrant {
        if (!_registre.estCoproprietaire(msg.sender)) revert NonAutorise(msg.sender);
        Resolution storage r = _resolutions[id];
        if (id != resolutionActive || id == 0 || r.statut != Statut.EnCours) revert StatutIncorrect(id);
        if (choix == Choix.Aucun) revert ChoixInvalide();
        if (bulletins[id][msg.sender].choix != Choix.Aucun) revert DejaVote(msg.sender);
        uint256 poids = token.balanceOf(msg.sender);
        if (poids == 0) revert AucunJeton();

        bulletins[id][msg.sender] = Bulletin(choix, poids);
        _votants[id].push(msg.sender);
        r.nombreVotants++;

        if (choix == Choix.Pour) r.pour += poids;
        else if (choix == Choix.Contre) r.contre += poids;
        else r.abstention += poids;

        emit VoteExprime(id, msg.sender, choix, poids);
        token.verrouiller(msg.sender, poids);
    }

    // ---------------------------------------------------------------- Restitution

    /**
     * @notice Termine la restitution s'il reste des votants apres la cloture.
     * @dev Ouvert a tous et meme en pause : les jetons ne peuvent retourner
     *      qu'a leur proprietaire d'origine.
     */
    function restituerJetons(uint256 id, uint256 maximum) external nonReentrant {
        if (id != resolutionActive || id == 0 || _resolutions[id].statut != Statut.Cloturee) {
            revert StatutIncorrect(id);
        }
        _restituer(id, maximum);
    }

    /// @dev Un curseur evite de modifier la liste : cout proportionnel au lot traite.
    function _restituer(uint256 id, uint256 maximum) private {
        Resolution storage r = _resolutions[id];
        address[] storage liste = _votants[id];
        uint256 debut = r.nombreRestitues;
        uint256 restant = liste.length - debut;
        uint256 fin = debut + (maximum < restant ? maximum : restant);

        // Effets avant interactions.
        r.nombreRestitues = fin;
        bool solde = fin == liste.length;
        if (solde) {
            r.statut = r.approuvee ? Statut.Approuvee : Statut.Rejetee;
            resolutionActive = 0;
        }

        for (uint256 i = debut; i < fin; ++i) {
            address votant = liste[i];
            uint256 montant = bulletins[id][votant].poids;
            emit JetonsRestitues(id, votant, montant);
            require(token.transfer(votant, montant), "Restitution impossible");
        }

        if (solde) emit ResolutionSoldee(id, r.statut);
    }

    // ---------------------------------------------------------------- Lecture

    /// @dev Utilise par le registre pour verifier la compatibilite du module.
    function registre() external view returns (address) {
        return address(_registre);
    }

    function voteEnCours() external view returns (bool) {
        return resolutionActive != 0;
    }

    function consulterResolution(uint256 id) external view returns (Resolution memory) {
        if (id == 0 || id > nombreResolutions) revert StatutIncorrect(id);
        return _resolutions[id];
    }
}

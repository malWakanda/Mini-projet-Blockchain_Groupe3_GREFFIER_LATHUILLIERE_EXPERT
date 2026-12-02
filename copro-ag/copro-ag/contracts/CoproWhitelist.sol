// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {CoproOwner} from "./CoproOwner.sol";
import {CoproToken} from "./CoproToken.sol";

/**
 * @title CoproWhitelist
 * @notice La liste blanche : inscription des wallets par les admins et
 *         distribution des jetons selon la surface.
 */
abstract contract CoproWhitelist is CoproOwner {
    bytes32 public constant COPROPRIETAIRE_ROLE = keccak256("COPROPRIETAIRE_ROLE");
    uint256 public constant SURFACE_MAX = 10_000; // m2, garde-fou contre les fautes de saisie

    CoproToken public immutable token;

    uint256 public nombreCoproprietaires;
    /// @notice Surface en m2 de chaque wallet whiteliste (0 = absent).
    mapping(address => uint256) public surface;

    event CoproprietaireAjoute(address indexed wallet, uint256 surfaceM2, uint256 jetons);
    event SurfaceModifiee(address indexed wallet, uint256 surfaceM2, uint256 jetons);
    event CoproprietaireRetire(address indexed wallet);

    error SurfaceInvalide(uint256 surfaceM2);

    constructor() {
        token = new CoproToken("Tantieme Copropriete", "TANT");
    }

    // ---------------------------------------------------------------- Admins

    /// @notice Inscrit un wallet et lui emet surface x surface jetons.
    function ajouterCoproprietaire(address wallet, uint256 surfaceM2)
        external
        onlyRole(SYNDIC_ROLE)
        whenNotPaused
        horsVote
    {
        if (
            wallet == address(0) || wallet == address(this) || wallet == address(token) || wallet == moduleVote
        ) revert AdresseInvalide(wallet);
        _verifierSurface(surfaceM2);
        if (!_grantRole(COPROPRIETAIRE_ROLE, wallet)) revert DejaInscrit(wallet);

        surface[wallet] = surfaceM2;
        nombreCoproprietaires++;
        uint256 jetons = calculerJetons(surfaceM2);
        emit CoproprietaireAjoute(wallet, surfaceM2, jetons);
        token.emettre(wallet, jetons);
    }

    /// @notice Corrige la surface et ajuste le solde en consequence.
    function modifierSurface(address wallet, uint256 surfaceM2)
        external
        onlyRole(SYNDIC_ROLE)
        whenNotPaused
        horsVote
    {
        if (!estCoproprietaire(wallet)) revert NonInscrit(wallet);
        _verifierSurface(surfaceM2);

        surface[wallet] = surfaceM2;
        uint256 cible = calculerJetons(surfaceM2);
        uint256 solde = token.balanceOf(wallet);
        emit SurfaceModifiee(wallet, surfaceM2, cible);
        if (cible > solde) token.emettre(wallet, cible - solde);
        else if (cible < solde) token.detruire(wallet, solde - cible);
    }

    /// @notice Retire un wallet (vente du lot) et detruit ses jetons.
    function retirerCoproprietaire(address wallet) external onlyRole(SYNDIC_ROLE) whenNotPaused horsVote {
        if (!_revokeRole(COPROPRIETAIRE_ROLE, wallet)) revert NonInscrit(wallet);

        delete surface[wallet];
        nombreCoproprietaires--;
        emit CoproprietaireRetire(wallet);
        token.detruire(wallet, token.balanceOf(wallet));
    }

    // ---------------------------------------------------------------- Lecture

    /// @notice Regle de repartition retenue : le carre de la surface.
    function calculerJetons(uint256 surfaceM2) public pure returns (uint256) {
        return surfaceM2 * surfaceM2;
    }

    function estCoproprietaire(address wallet) public view override returns (bool) {
        return hasRole(COPROPRIETAIRE_ROLE, wallet);
    }

    // ---------------------------------------------------------------- Interne

    function _verifierSurface(uint256 surfaceM2) internal pure {
        if (surfaceM2 == 0 || surfaceM2 > SURFACE_MAX) revert SurfaceInvalide(surfaceM2);
    }
}

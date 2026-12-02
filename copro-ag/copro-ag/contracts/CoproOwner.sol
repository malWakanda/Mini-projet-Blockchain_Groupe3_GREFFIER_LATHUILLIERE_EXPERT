// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {Ownable2Step} from "@openzeppelin/contracts/access/Ownable2Step.sol";
import {CoproAdmin, IModuleVote} from "./CoproAdmin.sol";

/**
 * @title CoproOwner
 * @notice L'owner : securite (pause), nomination des admins, nouvelles
 *         fonctionnalites (module de vote) et transfert de propriete.
 */
abstract contract CoproOwner is CoproAdmin, Ownable2Step {
    event SyndicAjoute(address indexed wallet);
    event SyndicRetire(address indexed wallet);
    event ModuleVoteModifie(address indexed ancien, address indexed nouveau);

    error AdresseInvalide(address wallet);
    error DejaInscrit(address wallet);
    error NonInscrit(address wallet);
    error ModuleInvalide(address module);

    constructor() Ownable(msg.sender) {}

    // ---------------------------------------------------------------- Admins

    function ajouterSyndic(address wallet) external onlyOwner {
        if (wallet == address(0)) revert AdresseInvalide(wallet);
        if (!_grantRole(SYNDIC_ROLE, wallet)) revert DejaInscrit(wallet);
        emit SyndicAjoute(wallet);
    }

    function retirerSyndic(address wallet) external onlyOwner {
        if (!_revokeRole(SYNDIC_ROLE, wallet)) revert NonInscrit(wallet);
        emit SyndicRetire(wallet);
    }

    // ---------------------------------------------------------------- Securite

    function pause() external onlyOwner {
        _pause();
    }

    function unpause() external onlyOwner {
        _unpause();
    }

    /// @notice Desactive : un contrat sans proprietaire ne pourrait plus etre administre.
    function renounceOwnership() public view override onlyOwner {
        revert OperationDesactivee();
    }

    // ---------------------------------------------------------------- Evolutions

    /// @notice Branche un nouveau module de vote (nouvelles fonctionnalites).
    function setModuleVote(address nouveau) external onlyOwner horsVote {
        // Le module doit etre un contrat qui pointe vers ce registre et n'est pas un coproprietaire.
        if (nouveau.code.length == 0 || estCoproprietaire(nouveau)) revert ModuleInvalide(nouveau);
        if (IModuleVote(nouveau).registre() != address(this)) revert ModuleInvalide(nouveau);
        emit ModuleVoteModifie(moduleVote, nouveau);
        moduleVote = nouveau;
    }

    /// @dev Defini dans CoproWhitelist.
    function estCoproprietaire(address wallet) public view virtual returns (bool);
}

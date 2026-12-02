// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {AccessControl} from "@openzeppelin/contracts/access/AccessControl.sol";
import {Pausable} from "@openzeppelin/contracts/utils/Pausable.sol";

/// @dev Ce que le registre attend d'un module de vote.
interface IModuleVote {
    function registre() external view returns (address);
    function voteEnCours() external view returns (bool);
}

/**
 * @title CoproAdmin
 * @notice Les admins (syndics) : definition du role, limite a 3, verrous
 *         qui s'appliquent a leurs actions et mise a jour de la reference d'AG.
 *         Leur nomination est dans CoproOwner, l'inscription des wallets dans
 *         CoproWhitelist, l'ouverture et la cloture des votes dans CoproVoting.
 */
abstract contract CoproAdmin is AccessControl, Pausable {
    bytes32 public constant SYNDIC_ROLE = keccak256("SYNDIC_ROLE");
    uint256 public constant MAX_SYNDICS = 3;

    uint256 public nombreSyndics;
    /// @notice Module de vote actif, branche par l'owner.
    address public moduleVote;
    string public referenceAG;

    event ReferenceAGModifiee(string nouvelleReference);

    error TropDeSyndics();
    error VoteOuvert();
    error OperationDesactivee();

    /// @dev La liste et les soldes sont figes tant qu'un vote ou une restitution est en cours.
    modifier horsVote() {
        if (moduleVote != address(0) && IModuleVote(moduleVote).voteEnCours()) revert VoteOuvert();
        _;
    }

    function setReferenceAG(string calldata nouvelleReference)
        external
        onlyRole(SYNDIC_ROLE)
        whenNotPaused
        horsVote
    {
        referenceAG = nouvelleReference;
        emit ReferenceAGModifiee(nouvelleReference);
    }

    /// @notice Desactive : un role abandonne pendant un vote bloquerait la restitution.
    function renounceRole(bytes32, address) public pure override {
        revert OperationDesactivee();
    }

    /// @dev Compte les syndics et impose la limite.
    function _grantRole(bytes32 role, address wallet) internal override returns (bool accorde) {
        accorde = super._grantRole(role, wallet);
        if (accorde && role == SYNDIC_ROLE) {
            if (nombreSyndics == MAX_SYNDICS) revert TropDeSyndics();
            nombreSyndics++;
        }
    }

    function _revokeRole(bytes32 role, address wallet) internal override returns (bool retire) {
        retire = super._revokeRole(role, wallet);
        if (retire && role == SYNDIC_ROLE) nombreSyndics--;
    }
}

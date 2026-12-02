// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {CoproWhitelist} from "./CoproWhitelist.sol";

/**
 * @title CoproRegistry
 * @notice Contrat principal, le seul a deployer avec le module de vote.
 *         Il assemble CoproAdmin, CoproOwner et CoproWhitelist par heritage
 *         et porte l'identite de la copropriete.
 */
contract CoproRegistry is CoproWhitelist {
    string public numeroImmatriculation;
    string public adresseBien;

    constructor(
        string memory _numeroImmatriculation,
        string memory _adresseBien,
        string memory _referenceAG
    ) {
        numeroImmatriculation = _numeroImmatriculation;
        adresseBien = _adresseBien;
        referenceAG = _referenceAG;
    }
}
